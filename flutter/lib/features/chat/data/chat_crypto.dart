import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:pointycastle/api.dart';

import 'package:pinenacl/x25519.dart' as nacl;

/// Device keys live in secure storage. A new box is sealed for each
/// registered recipient, including this device for outgoing history.
class ChatCrypto {
  ChatCrypto([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;
  static const String _keyPrefix = 'ss.conv_key.';
  static const int _tagBits = 128;

  late nacl.PrivateKey _private;
  // Keep a small per-chat cache of shared keys. Each encryption still uses a fresh nonce.
  final _boxes = <String, nacl.Box>{};
  final _legacyKeys = <String, Uint8List>{};

  Future<String> initialize(String userId) async {
    _boxes.clear();
    final name = 'ss.box.v1.$userId';
    final saved = await _storage.read(key: name);
    _private = saved == null
        ? nacl.PrivateKey.generate()
        : nacl.PrivateKey(base64Decode(saved));
    if (saved == null) {
      await _storage.write(
          key: name, value: base64Encode(_private.asTypedList));
    }
    return publicKey;
  }

  String get publicKey => base64Encode(_private.publicKey.asTypedList);

  nacl.Box _box(String peer) {
    final cached = _boxes[peer];
    if (cached != null) return cached;
    if (_boxes.length >= 8) _boxes.remove(_boxes.keys.first);
    return _boxes[peer] = nacl.Box(
        myPrivateKey: _private,
        theirPublicKey: nacl.PublicKey(base64Decode(peer)));
  }

  Map<String, dynamic> sealFor(String peer, String deviceId,
      String conversationId, String clientId, String text) {
    final data = utf8.encode(jsonEncode(
        {'conversation': conversationId, 'clientId': clientId, 'text': text}));
    final sealed = _box(peer).encrypt(Uint8List.fromList(data));
    return {
      'deviceId': deviceId,
      'messageType': 4,
      'iv': publicKey,
      'ciphertext': base64Encode(sealed.asTypedList)
    };
  }

  String openBox(String sender, String ciphertext, String conversationId,
      String clientId) {
    final plain = _box(sender)
        .decrypt(nacl.EncryptedMessage.fromList(base64Decode(ciphertext)));
    final data = jsonDecode(utf8.decode(plain)) as Map;
    if (data['conversation'] != conversationId ||
        data['clientId'] != clientId) {
      throw const FormatException('Wrong message context');
    }
    return data['text'] as String;
  }

  // Read existing local AES messages without creating replacement keys.
  Future<Uint8List> _conversationKey(String conversationId) async {
    final cached = _legacyKeys[conversationId];
    if (cached != null) return cached;
    final saved = await _storage.read(key: '$_keyPrefix$conversationId');
    if (saved == null) throw const FormatException('Missing legacy key');
    return _legacyKeys[conversationId] = base64Decode(saved);
  }

  Future<Map<String, dynamic>> open({
    required String conversationId,
    required String ciphertext,
    required String iv,
  }) async {
    final Uint8List key = await _conversationKey(conversationId);
    final GCMBlockCipher cipher = GCMBlockCipher(AESEngine())
      ..init(
          false,
          AEADParameters(
              KeyParameter(key), _tagBits, base64Decode(iv), Uint8List(0)));
    final Uint8List plain = cipher.process(base64Decode(ciphertext));
    return Map<String, dynamic>.from(jsonDecode(utf8.decode(plain)) as Map);
  }
}
