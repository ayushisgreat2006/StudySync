/// Pure Dart timer math. Mirrors backend/src/utils/timerMath.ts so the
/// phone and the server agree, and so this file is easy to unit test.

enum TimerMode { stopwatch, countdown, pomodoro }

enum TimerStatus { running, paused, stopped }

class TimerSnapshot {
  const TimerSnapshot({
    required this.id,
    required this.status,
    required this.mode,
    required this.startedAtMs,
    required this.accumulatedMs,
    required this.targetMinutes,
    this.subjectId,
    this.pausedAtMs,
  });

  final String id;
  final TimerStatus status;
  final TimerMode mode;
  final int? startedAtMs;
  final int accumulatedMs;
  final int targetMinutes;
  final String? subjectId;
  final int? pausedAtMs;

  bool get isRunning => status == TimerStatus.running;
  bool get isPaused => status == TimerStatus.paused;

  int elapsedMsAt(int nowMs) => elapsedMs(
        status: status,
        startedAtMs: startedAtMs,
        accumulatedMs: accumulatedMs,
        nowMs: nowMs,
      );

  int targetMs() => targetMinutes * 60 * 1000;
}

int elapsedMs({
  required TimerStatus status,
  required int? startedAtMs,
  required int accumulatedMs,
  required int nowMs,
}) {
  if (status != TimerStatus.running || startedAtMs == null) return accumulatedMs < 0 ? 0 : accumulatedMs;
  final int delta = nowMs - startedAtMs;
  return accumulatedMs + (delta < 0 ? 0 : delta);
}

int remainingMs({required int elapsed, required int targetMs}) {
  final int left = targetMs - elapsed;
  return left < 0 ? 0 : left;
}

/// Pomodoro plan: returns the current block and the time left in it.
class PomodoroPhase {
  const PomodoroPhase({
    required this.isBreak,
    required this.index,
    required this.remainingMs,
    required this.blockMs,
  });

  final bool isBreak;
  final int index;
  final int remainingMs;
  final int blockMs;
}

PomodoroPhase pomodoroPhase({
  required int elapsedMs,
  required int focusMs,
  required int breakMs,
  int rounds = 4,
}) {
  final int cycle = focusMs + breakMs;
  final int total = cycle * rounds;
  final int pos = total > 0 ? elapsedMs % total : 0;
  final int index = cycle > 0 ? pos ~/ cycle : 0;
  final int inCycle = cycle > 0 ? pos % cycle : 0;
  if (inCycle < focusMs) {
    return PomodoroPhase(isBreak: false, index: index, remainingMs: focusMs - inCycle, blockMs: focusMs);
  }
  return PomodoroPhase(isBreak: true, index: index, remainingMs: cycle - inCycle, blockMs: breakMs);
}

/// Anti-cheat: seconds the app was in the background before auto pause.
bool shouldAutoPause({
  required int backgroundedAtMs,
  required int nowMs,
  required int limitSeconds,
}) {
  if (limitSeconds <= 0) return false;
  return nowMs - backgroundedAtMs >= limitSeconds * 1000;
}

/// Offline queue entry for a start/stop pair made without a network.
class OfflineSegment {
  const OfflineSegment({
    required this.clientId,
    required this.startedAtMs,
    required this.endedAtMs,
    required this.mode,
    this.subjectId,
  });

  final String clientId;
  final int startedAtMs;
  final int endedAtMs;
  final TimerMode mode;
  final String? subjectId;

  int get seconds => ((endedAtMs - startedAtMs) / 1000).floor();

  Map<String, dynamic> toSyncJson() => <String, dynamic>{
        'clientId': clientId,
        'startedAtMs': startedAtMs,
        'endedAtMs': endedAtMs,
        'mode': mode.name,
        'subjectId': subjectId,
      };
}
