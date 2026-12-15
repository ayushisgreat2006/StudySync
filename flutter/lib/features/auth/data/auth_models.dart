class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    required this.username,
    required this.displayName,
    required this.timezone,
    required this.dailyGoalMinutes,
  });

  final String id;
  final String email;
  final String username;
  final String displayName;
  final String timezone;
  final int dailyGoalMinutes;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      username: json['username'] as String? ?? '',
      displayName: json['displayName'] as String? ?? 'Student',
      timezone: json['timezone'] as String? ?? 'UTC',
      dailyGoalMinutes: (json['dailyGoalMinutes'] as num?)?.toInt() ?? 180,
    );
  }
}

class DeviceInfo {
  const DeviceInfo({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.lastActiveAt,
    required this.current,
  });

  final String deviceId;
  final String name;
  final String platform;
  final DateTime? lastActiveAt;
  final bool current;

  factory DeviceInfo.fromJson(Map<String, dynamic> json) {
    return DeviceInfo(
      deviceId: json['deviceId'] as String? ?? '',
      name: json['name'] as String? ?? 'Phone',
      platform: json['platform'] as String? ?? 'android',
      lastActiveAt: DateTime.tryParse(json['lastActiveAt'] as String? ?? ''),
      current: json['current'] as bool? ?? false,
    );
  }
}
