import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../storage/secure_store.dart';

/// Thrown for any non-2xx answer. `code` mirrors the server error code.
class ApiException implements Exception {
  ApiException(this.statusCode, this.code, this.message, [this.details]);

  final int statusCode;
  final String code;
  final String message;
  final Object? details;

  bool get isLocked => statusCode == 423 || code == 'chat_locked';
  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient(this._store)
      : _dio = Dio(
          BaseOptions(
            baseUrl: AppConfig.normalizedApiBaseUrl,
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 25),
            headers: {'Content-Type': 'application/json'},
          ),
        ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions options, RequestInterceptorHandler handler) async {
          final String? token = await _store.accessToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (DioException error, ErrorInterceptorHandler handler) async {
          final Response<dynamic>? response = error.response;
          final int status = response?.statusCode ?? 0;
          final bool alreadyRetried = error.requestOptions.extra['retried'] == true;
          if (status == 401 && !alreadyRetried && !_isAuthPath(error.requestOptions.path)) {
            final bool refreshed = await _refresh();
            if (refreshed) {
              try {
                final Response<dynamic> retry = await _dio.fetch<dynamic>(
                  error.requestOptions
                    ..extra['retried'] = true
                    ..headers['Authorization'] = 'Bearer ${await _store.accessToken()}',
                );
                return handler.resolve(retry);
              } catch (_) {
                // Fall through to the original error.
              }
            }
          }
          handler.next(error);
        },
      ),
    );
  }

  final Dio _dio;
  final SecureStore _store;
  Future<bool>? _refreshing;

  Dio get raw => _dio;

  bool _isAuthPath(String path) =>
      path.contains('/auth/login') || path.contains('/auth/register') || path.contains('/auth/refresh');

  /// Single-flight refresh: many parallel 401s share one refresh call.
  Future<bool> _refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    final String? refresh = await _store.refreshToken();
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final Response<dynamic> res = await Dio(BaseOptions(baseUrl: AppConfig.normalizedApiBaseUrl))
          .post<dynamic>('/auth/refresh', data: {
        'refreshToken': refresh,
        'device': {
          'deviceId': await _store.deviceId(),
          'name': 'Android phone',
          'platform': 'android',
          'appVersion': '1.0.0',
        },
      });
      final Map<String, dynamic> data = Map<String, dynamic>.from(res.data as Map);
      await _store.saveSession(
        access: data['accessToken'] as String,
        refresh: data['refreshToken'] as String,
        userId: await _store.userId() ?? '',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async {
    return _wrap(() => _dio.get<dynamic>(path, queryParameters: query));
  }

  Future<Map<String, dynamic>> post(String path, {Object? body}) async {
    return _wrap(() => _dio.post<dynamic>(path, data: body));
  }

  Future<Map<String, dynamic>> patch(String path, {Object? body}) async {
    return _wrap(() => _dio.patch<dynamic>(path, data: body));
  }

  Future<Map<String, dynamic>> put(String path, {Object? body}) async {
    return _wrap(() => _dio.put<dynamic>(path, data: body));
  }

  Future<Map<String, dynamic>> delete(String path, {Object? body}) async {
    return _wrap(() => _dio.delete<dynamic>(path, data: body));
  }

  Future<Map<String, dynamic>> _wrap(Future<Response<dynamic>> Function() call) async {
    try {
      final Response<dynamic> res = await call();
      final dynamic data = res.data;
      if (data is Map<String, dynamic>) return data;
      if (data is Map) return Map<String, dynamic>.from(data);
      return <String, dynamic>{'data': data};
    } on DioException catch (e) {
      final dynamic payload = e.response?.data;
      String code = 'network_error';
      String message = 'Cannot reach the server. Check your network.';
      Object? details;
      if (payload is Map) {
        final dynamic error = payload['error'];
        if (error is Map) {
          code = (error['code'] as String?) ?? code;
          message = (error['message'] as String?) ?? message;
          details = error['details'];
        }
      }
      throw ApiException(e.response?.statusCode ?? 0, code, message, details);
    }
  }
}
