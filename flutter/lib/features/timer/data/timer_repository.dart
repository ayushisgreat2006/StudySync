import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../auth/application/auth_controller.dart';
import '../domain/timer_math.dart';

class TimerRepository {
  TimerRepository(this._api, this.owner);

  final ApiClient _api;
  final String owner;
  String get _prefix => 'ss.timer.v2.$owner.';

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

  // Cache the server snapshot for a restart without connectivity. A durable
  // stop always takes precedence over a cached running snapshot.
  String get _activeKey => 'ss.timer.active.$owner';

  Future<void> cacheActive(TimerSnapshot? timer) async {
    final prefs = await SharedPreferences.getInstance();
    if (timer == null) {
      await prefs.remove(_activeKey);
    } else {
      await prefs.setString(_activeKey, jsonEncode(_row(timer)));
    }
  }

  // One key per timer. Finishing replaces its running record in a single
  // write. Acknowledging an older stop cannot overwrite newer entries.
  Future<void> save(TimerSnapshot timer, {int? stoppedAt}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
        '$_prefix${timer.id}', jsonEncode(_row(timer, stoppedAt)))) {
      throw StateError('Could not save timer');
    }
  }

  Map<String, dynamic> _row(TimerSnapshot timer, [int? stoppedAt]) =>
      <String, dynamic>{
        'id': timer.id,
        'mode': timer.mode.name,
        'subjectId': timer.subjectId,
        'targetMinutes': timer.targetMinutes,
        'status': timer.status.name,
        'startedAt': timer.startedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(timer.startedAtMs!,
                    isUtc: true)
                .toIso8601String(),
        'accumulatedMs': timer.accumulatedMs,
        'pausedAt': timer.pausedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(timer.pausedAtMs!,
                    isUtc: true)
                .toIso8601String(),
        if (stoppedAt != null) 'stoppedAtMs': stoppedAt,
      };
  Future<(TimerSnapshot?, Map<String, int>)> restore() async {
    final prefs = await SharedPreferences.getInstance();
    TimerSnapshot? running;
    final pending = <String, int>{};
    for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
      final row = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
      final end = row['stoppedAtMs'] as int?;
      if (end == null) {
        running = parseTimer(row);
      } else {
        pending[row['id'] as String] = end;
      }
    }
    final cached = prefs.getString(_activeKey);
    if (running == null && pending.isEmpty && cached != null) {
      running = parseTimer(jsonDecode(cached) as Map<String, dynamic>);
    }
    return (running, pending);
  }

  Future<void> syncStop(String id, int end) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_prefix$id';
    if (id.startsWith('local-')) {
      final timer = parseTimer(
          jsonDecode(prefs.getString(key)!) as Map<String, dynamic>)!;
      final elapsed = timer.elapsedMsAt(end);
      if (elapsed > 0) {
        final until = timer.pausedAtMs ?? end;
        final segment = OfflineSegment(
            clientId: id,
            startedAtMs: until - elapsed,
            endedAtMs: until,
            mode: timer.mode,
            subjectId: timer.subjectId);
        await _api.post('/timer/sync', body: segment.toSyncJson());
      }
    } else {
      await _api.post('/timer/stop', body: {'timerId': id, 'stoppedAtMs': end});
      final cached = prefs.getString(_activeKey);
      if (cached != null && jsonDecode(cached)['id'] == id) {
        await prefs.remove(_activeKey);
      }
    }
    if (!await prefs.remove(key)) throw StateError('Could not clear timer');
  }
}

final timerRepositoryProvider = Provider<TimerRepository>((ref) {
  final owner = ref.watch(authControllerProvider.select((s) => s.user?.id));
  return TimerRepository(ref.watch(apiClientProvider), owner ?? 'signed-out');
});
