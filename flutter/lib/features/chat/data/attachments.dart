import 'dart:typed_data' show BytesBuilder;
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import '../../../core/network/api_client.dart';

const attachmentChannel = MethodChannel('studysync/attachments');
const maxUpload = 10 * 1024 * 1024;

Uint8List transformFile(
    ({Uint8List bytes, String key, String nonce, bool encrypt}) job) {
  final cipher = GCMBlockCipher(AESEngine())
    ..init(
        job.encrypt,
        AEADParameters(KeyParameter(base64Decode(job.key)), 128,
            base64Decode(job.nonce), Uint8List(0)));
  return cipher.process(job.bytes);
}

String randomSecret(int length) {
  final rng = Random.secure();
  return base64Encode(List.generate(length, (_) => rng.nextInt(256)));
}

String? telegramPack(String input) {
  final value = input.trim();
  final match = RegExp(
          r'^(?:(?:https?://)?(?:www\.)?t\.me/addstickers/)?([a-zA-Z0-9_]{1,120})/?$')
      .firstMatch(value);
  return match?.group(1);
}

class Attachment {
  Attachment(this.name, this.mime, this.url, this.key, this.nonce, this.size);
  final String name, mime, url, key, nonce;
  final int size;
  String encode() => jsonEncode({
        'name': name,
        'mime': mime,
        'url': url,
        'key': key,
        'nonce': nonce,
        'size': size
      });
  static Attachment? parse(String? payload) {
    try {
      final m = jsonDecode(payload!) as Map;
      final uri = Uri.parse(m['url']);
      if (uri.scheme != 'https' ||
          uri.host != 'res.cloudinary.com' ||
          uri.userInfo.isNotEmpty ||
          uri.port != 443 ||
          !uri.path.contains('/raw/upload/')) {
        return null;
      }
      if (m['size'] is! int || m['size'] <= 0 || m['size'] > maxUpload - 16) {
        return null;
      }
      if (base64Decode(m['key']).length != 32 ||
          base64Decode(m['nonce']).length != 12) {
        return null;
      }
      return Attachment(m['name'], m['mime'], uri.toString(), m['key'],
          m['nonce'], m['size']);
    } catch (_) {
      return null;
    }
  }

  static Dio get _cloud => Dio(BaseOptions(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
      sendTimeout: const Duration(seconds: 90)));

  static Future<Attachment> upload(
      ApiClient api, Map file, ValueChanged<double> progress) async {
    final bytes = file['bytes'] as Uint8List;
    final config = await api.post('/media/sign', body: {'resourceType': 'raw'});
    if (bytes.length + 16 > maxUpload ||
        bytes.length + 16 > config['maxBytes']) {
      throw const FormatException('File exceeds the upload limit');
    }
    final key = randomSecret(32), nonce = randomSecret(12);
    final sealed = await compute(
        transformFile, (bytes: bytes, key: key, nonce: nonce, encrypt: true));
    final result = await _cloud.post(config['uploadUrl'],
        data: FormData.fromMap({
          'folder': config['folder'],
          'public_id': config['publicId'],
          'timestamp': config['timestamp'],
          'api_key': config['apiKey'],
          'signature': config['signature'],
          'file': MultipartFile.fromBytes(sealed, filename: 'data.bin')
        }), onSendProgress: (n, total) {
      if (total > 0) progress(n / total);
    });
    return Attachment(file['name'], file['mime'], result.data['secure_url'],
        key, nonce, bytes.length);
  }

  Future<Uint8List> download() async {
    final response = await _cloud.get<ResponseBody>(url,
        options: Options(responseType: ResponseType.stream));
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream) {
      if (buffer.length + chunk.length > size + 16) {
        throw const FormatException('Invalid size');
      }
      buffer.add(chunk);
    }
    if (buffer.length != size + 16) {
      throw const FormatException('Incomplete download');
    }
    return compute(transformFile,
        (bytes: buffer.takeBytes(), key: key, nonce: nonce, encrypt: false));
  }
}
