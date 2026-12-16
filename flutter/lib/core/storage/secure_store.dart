import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Tokens, device id and the chat session unlock time live here.
/// Backed by the Android Keystore through flutter_secure_storage.
class SecureStore {
  SecureStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  static const String _kAccess = 'ss.access';
  static const String _kRefresh = 'ss.refresh';
  static const String _kDeviceId = 'ss.device_id';
  static const String _kChatUnlock = 'ss.chat_unlock_until';
  static const String _kUserId = 'ss.user_id';

  Future<String> deviceId() async {
    final String? existing = await _storage.read(key: _kDeviceId);
    if (existing != null && existing.isNotEmpty) return existing;
    final Random rnd = Random.secure();
    final String id =
        List<int>.generate(16, (_) => rnd.nextInt(256)).map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
    await _storage.write(key: _kDeviceId, value: id);
    return id;
  }

  Future<String?> accessToken() => _storage.read(key: _kAccess);
  Future<String?> refreshToken() => _storage.read(key: _kRefresh);
  Future<String?> userId() => _storage.read(key: _kUserId);

  Future<void> saveSession({
    required String access,
    required String refresh,
    required String userId,
  }) async {
    await _storage.write(key: _kAccess, value: access);
    await _storage.write(key: _kRefresh, value: refresh);
    await _storage.write(key: _kUserId, value: userId);
  }

  Future<void> saveProfile(String value) => _storage.write(key: 'ss.profile', value: value);
  Future<String?> profile() => _storage.read(key: 'ss.profile');

  Future<void> clearSession() async {
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
    await _storage.delete(key: _kUserId);
    await _storage.delete(key: 'ss.profile');
    await _storage.delete(key: _kChatUnlock);
  }

  /// Chat unlock lasts until the app is backgrounded or the timer runs out.
  Future<void> markChatUnlocked({bool decoy = false}) => _storage.write(
        key: _kChatUnlock,
        value: '${DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch}|$decoy',
      );

  Future<bool> isChatUnlocked() async {
    final String? raw = await _storage.read(key: _kChatUnlock);
    if (raw == null) return false;
    final int until = int.tryParse(raw.split('|').first) ?? 0;
    return DateTime.now().millisecondsSinceEpoch < until;
  }

  Future<bool> isDecoyMode() async {
    final String? raw = await _storage.read(key: _kChatUnlock);
    if (raw == null) return false;
    return raw.split('|').last == 'true';
  }

  Future<void> lockChat() => _storage.delete(key: _kChatUnlock);
}
