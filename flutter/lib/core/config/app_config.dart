/// Build-time configuration. All values come from --dart-define.
///
///   flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080 \
///               --dart-define=SOCKET_URL=http://10.0.2.2:8080
class AppConfig {
  const AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  static const String socketUrl = String.fromEnvironment(
    'SOCKET_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  /// Media upload needs Cloudinary turned on at the backend.
  static const bool enableMedia = bool.fromEnvironment('ENABLE_MEDIA', defaultValue: false);

  /// WebRTC alarm calls. Off by default so the APK builds without extra libs.
  static const bool enableCalls = bool.fromEnvironment('ENABLE_CALLS', defaultValue: true);

  /// Firebase push. Needs google-services.json; off until you add it.
  static const bool enablePush = bool.fromEnvironment('ENABLE_PUSH', defaultValue: false);

  static String get normalizedApiBaseUrl => apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;

  static String get normalizedSocketUrl => socketUrl.endsWith('/')
      ? socketUrl.substring(0, socketUrl.length - 1)
      : socketUrl;
}
