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

  /// Study partner alarms. Android push is configured at build time.
  static const bool enableCalls = bool.fromEnvironment('ENABLE_CALLS', defaultValue: true);

  static String get normalizedApiBaseUrl => apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;

  static String get normalizedSocketUrl => socketUrl.endsWith('/')
      ? socketUrl.substring(0, socketUrl.length - 1)
      : socketUrl;
}
