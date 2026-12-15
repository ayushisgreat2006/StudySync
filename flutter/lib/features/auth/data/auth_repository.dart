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
    return AppUser.fromJson(Map<String, dynamic>.from(res['user'] as Map));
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
    return AppUser.fromJson(Map<String, dynamic>.from(res['user'] as Map));
  }

  Future<void> _persist(Map<String, dynamic> res) async {
    final Map<String, dynamic> user = Map<String, dynamic>.from(res['user'] as Map);
    await _store.saveSession(
      access: res['accessToken'] as String,
      refresh: res['refreshToken'] as String,
      userId: user['id'] as String,
    );
  }

  Future<AppUser?> me() async {
    final String? token = await _store.accessToken();
    if (token == null || token.isEmpty) return null;
    try {
      final Map<String, dynamic> res = await _api.get('/auth/me');
      return AppUser.fromJson(Map<String, dynamic>.from(res['user'] as Map));
    } on ApiException {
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
      return res['mode'] as String? ?? 'real';
    } on ApiException {
      return null;
    }
  }
}
