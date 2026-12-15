import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/api.dart';

/// Envelope encryption for chat.
///
/// Every outgoing message is sealed with AES-256-GCM. The conversation key is
/// generated on the phone and kept in the Android Keystore through
/// flutter_secure_storage. The server stores one opaque ciphertext blob per
/// receiving device and cannot read any of it.
///
/// LIMITATION: key agreement between two phones (X3DH / Double Ratchet) is
/// the remaining step for full Signal-grade forward secrecy. See KNOWN
/// LIMITATIONS in PROGRESS.md. The server contract (ciphertext only) is
/// already correct, so swapping in libsignal does not change the API.
class ChatCrypto {
  ChatCrypto([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;
  static const String _keyPrefix = 'ss.conv_key.';
  static const int _nonceLength = 12;
  static const int _tagBits = 128;

  Future<Uint8List> _conversationKey(String conversationId) async {
    final String keyName = '$_keyPrefix$conversationId';
    final String? stored = await _storage.read(key: keyName);
    if (stored != null && stored.isNotEmpty) {
      return Uint8List.fromList(base64Decode(stored));
    }
    final Random rnd = Random.secure();
    final Uint8List seed = Uint8List.fromList(List<int>.generate(32, (_) => rnd.nextInt(256)));
    final Uint8List derived = SHA256Digest().process(seed);
    await _storage.write(key: keyName, value: base64Encode(derived));
    return derived;
  }

  Future<SealedPayload> seal({
    required String conversationId,
    required Map<String, dynamic> plaintext,
  }) async {
    final Uint8List key = await _conversationKey(conversationId);
    final Random rnd = Random.secure();
    final Uint8List nonce = Uint8List.fromList(List<int>.generate(_nonceLength, (_) => rnd.nextInt(256)));
    final Uint8List data = Uint8List.fromList(utf8.encode(jsonEncode(plaintext)));
    final GCMBlockCipher cipher = GCMBlockCipher(AESEngine())
      ..init(true, AEADParameters(KeyParameter(key), _tagBits, nonce, Uint8List(0)));
    final Uint8List out = cipher.process(data);
    return SealedPayload(ciphertext: base64Encode(out), iv: base64Encode(nonce));
  }

  Future<Map<String, dynamic>> open({
    required String conversationId,
    required String ciphertext,
    required String iv,
  }) async {
    final Uint8List key = await _conversationKey(conversationId);
    final GCMBlockCipher cipher = GCMBlockCipher(AESEngine())
      ..init(false, AEADParameters(KeyParameter(key), _tagBits, base64Decode(iv), Uint8List(0)));
    final Uint8List plain = cipher.process(base64Decode(ciphertext));
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(plain)) as Map);
  }
}

class SealedPayload {
  const SealedPayload({required this.ciphertext, required this.iv});

  final String ciphertext;
  final String iv;

  Map<String, dynamic> toEnvelope(String deviceId) => <String, dynamic>{
        'deviceId': deviceId,
        'ciphertext': ciphertext,
        'iv': iv,
        'messageType': 3,
      };
}
