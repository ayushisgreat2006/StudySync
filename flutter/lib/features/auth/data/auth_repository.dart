import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../../../core/storage/secure_store.dart';
import 'auth_models.dart';

class AuthRepository {
  AuthRepository(this._api, this._store);

  final ApiClient _api;
  final SecureStore _store;

  Map<String, dynamic> _devicePayload(String deviceId) => <String, dynamic>{
        'deviceId': deviceId,
        'name': 'Android phone',
        'platform': 'android',
        'appVersion': '1.0.0',
      };

  Future<AppUser> login({required String email, required String password}) async {
    final String deviceId = await _store.deviceId();
    final Map<String, dynamic> res = await _api.post('/auth/login', body: <String, dynamic>{
      'email': email.trim(),
      'password': password,
      'device': _devicePayload(deviceId),
    });
    await _persist(res);
    return _remember(res);
  }

  Future<AppUser> register({
    required String email,
    required String username,
    required String displayName,
    required String password,
    required String timezone,
  }) async {
    final String deviceId = await _store.deviceId();
    final Map<String, dynamic> res = await _api.post('/auth/register', body: <String, dynamic>{
      'email': email.trim(),
      'username': username.trim().toLowerCase(),
      'displayName': displayName.trim(),
      'password': password,
      'timezone': timezone,
      'device': _devicePayload(deviceId),
    });
    await _persist(res);
    return _remember(res);
  }

  Future<void> _persist(Map<String, dynamic> res) async {
    final Map<String, dynamic> user = Map<String, dynamic>.from(res['user'] as Map);
    await _store.saveSession(
      access: res['accessToken'] as String,
      refresh: res['refreshToken'] as String,
      userId: user['id'] as String,
    );
  }

  Future<AppUser> updateProfile(Map<String,dynamic> fields) async {
    final res = await _api.patch('/auth/me', body: fields);
    return _remember(res);
  }

  Future<AppUser> _remember(Map<String, dynamic> res) async {
    final user = AppUser.fromJson(Map<String, dynamic>.from(res['user'] as Map));
    await _store.saveProfile(jsonEncode({
      'id': user.id, 'email': user.email, 'username': user.username,
      'displayName': user.displayName, 'timezone': user.timezone,
      'dailyGoalMinutes': user.dailyGoalMinutes,
    }));
    return user;
  }

  Future<AppUser?> me() async {
    final String? token = await _store.accessToken();
    if (token == null || token.isEmpty) return null;
    try {
      final Map<String, dynamic> res = await _api.get('/auth/me');
      return await _remember(res);
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) await _store.clearSession();
      // Only restore a prior session on a transport outage. An auth
      // rejection must still lead to sign-in.
      if (e.statusCode == 0 || e.statusCode >= 500) {
        final raw = await _store.profile();
        if (raw != null) {
          final user = AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
          if (user.id == await _store.userId()) return user;
        }
      }
      return null;
    }
  }

  Future<void> logout() async {
    try {
      await _api.post('/auth/logout');
    } on ApiException {
      // Signing out locally must always work.
    }
    await _store.clearSession();
  }

  Future<List<DeviceInfo>> devices() async {
    final Map<String, dynamic> res = await _api.get('/devices');
    final List<dynamic> rows = (res['devices'] as List<dynamic>?) ?? <dynamic>[];
    return rows.map((dynamic e) => DeviceInfo.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> revokeDevice(String deviceId) async {
    await _api.post('/devices/revoke', body: <String, dynamic>{'deviceId': deviceId});
  }

  Future<bool> hasChatPassword() async {
    final result = await _api.get('/auth/chat-password/status');
    return result['configured'] != false;
  }

  Future<bool> setChatPassword(String password, {String? decoy}) async {
    await _api.put('/auth/chat-password', body: <String, dynamic>{
      'password': password,
      if (decoy != null && decoy.isNotEmpty) 'decoyPassword': decoy,
    });
    return true;
  }

  /// Returns 'real', 'decoy' or null when the password is wrong.
  Future<String?> verifyChatPassword(String password) async {
    try {
      final Map<String, dynamic> res = await _api.post('/auth/chat-password/verify', body: <String, dynamic>{
        'password': password,
      });
      final mode = res['mode'];
      if (mode == 'real' || mode == 'decoy') return mode as String;
      return null;
    } on ApiException catch (e) {
      if (e.code == 'wrong_chat_password' || (e.statusCode == 401 && e.message == 'Wrong password')) return null;
      rethrow;
    }
  }
}
