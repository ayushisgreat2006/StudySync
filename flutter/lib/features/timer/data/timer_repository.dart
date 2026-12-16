import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../domain/timer_math.dart';

class TimerRepository {
  TimerRepository(this._api);

  final ApiClient _api;
  static const String _queueKey = 'ss.timer.queue';

  TimerSnapshot? parseTimer(Map<String, dynamic>? json) {
    if (json == null) return null;
    final String? startedAt = json['startedAt'] as String?;
    return TimerSnapshot(
      id: json['id'] as String,
      status: _statusFrom(json['status'] as String?),
      mode: _modeFrom(json['mode'] as String?),
      startedAtMs: startedAt == null
          ? null
          : DateTime.parse(startedAt).millisecondsSinceEpoch,
      accumulatedMs: (json['accumulatedMs'] as num?)?.toInt() ?? 0,
      targetMinutes: (json['targetMinutes'] as num?)?.toInt() ?? 0,
      subjectId: json['subjectId'] as String?,
      pausedAtMs: json['pausedAt'] == null
          ? null
          : DateTime.tryParse(json['pausedAt'] as String)
              ?.millisecondsSinceEpoch,
    );
  }

  TimerStatus _statusFrom(String? raw) {
    switch (raw) {
      case 'paused':
        return TimerStatus.paused;
      case 'stopped':
        return TimerStatus.stopped;
      default:
        return TimerStatus.running;
    }
  }

  TimerMode _modeFrom(String? raw) {
    switch (raw) {
      case 'countdown':
        return TimerMode.countdown;
      case 'pomodoro':
        return TimerMode.pomodoro;
      default:
        return TimerMode.stopwatch;
    }
  }

  Future<(TimerSnapshot?, int)> active() async {
    final Map<String, dynamic> res = await _api.get('/timer/active');
    final dynamic timer = res['timer'];
    return (
      timer is Map ? parseTimer(Map<String, dynamic>.from(timer)) : null,
      (res['serverNow'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<TimerSnapshot?> start({
    required TimerMode mode,
    required String? subjectId,
    required int targetMinutes,
    int focusMinutes = 25,
    int breakMinutes = 5,
    int rounds = 4,
  }) async {
    final Map<String, dynamic> res =
        await _api.post('/timer/start', body: <String, dynamic>{
      'mode': mode.name,
      'subjectId': subjectId,
      'targetMinutes': targetMinutes,
      'focusMinutes': focusMinutes,
      'breakMinutes': breakMinutes,
      'rounds': rounds,
    });
    return parseTimer(Map<String, dynamic>.from(res['timer'] as Map));
  }

  Future<TimerSnapshot?> pause() async {
    final Map<String, dynamic> res = await _api.post('/timer/pause');
    return parseTimer(Map<String, dynamic>.from(res['timer'] as Map));
  }

  Future<TimerSnapshot?> resume() async {
    final Map<String, dynamic> res = await _api.post('/timer/resume');
    return parseTimer(Map<String, dynamic>.from(res['timer'] as Map));
  }

  Future<void> stop() async {
    await _api.post('/timer/stop');
  }

  /// Offline segments wait here until the network is back.
  Future<void> enqueue(OfflineSegment segment) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> raw = prefs.getStringList(_queueKey) ?? <String>[];
    raw.add(jsonEncode(segment.toSyncJson()));
    await prefs.setStringList(_queueKey, raw);
  }

  Future<int> flushQueue() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> raw = prefs.getStringList(_queueKey) ?? <String>[];
    if (raw.isEmpty) return 0;
    final List<String> remaining = <String>[];
    int sent = 0;
    for (final String item in raw) {
      try {
        await _api.post('/timer/sync',
            body: jsonDecode(item) as Map<String, dynamic>);
        sent += 1;
      } on ApiException catch (e) {
        // 400 means the server rejected it for good; keep only real failures.
        if (e.statusCode == 0 || e.statusCode >= 500) remaining.add(item);
      }
    }
    await prefs.setStringList(_queueKey, remaining);
    return sent;
  }

  Future<int> queueLength() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_queueKey) ?? <String>[]).length;
  }
}

final Provider<TimerRepository> timerRepositoryProvider =
    Provider<TimerRepository>((Ref ref) {
  return TimerRepository(ref.watch(apiClientProvider));
});
