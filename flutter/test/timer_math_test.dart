import 'package:flutter_test/flutter_test.dart';
import 'package:studysync/core/utils/time_utils.dart';
import 'package:studysync/features/timer/domain/timer_math.dart';

void main() {
  group('elapsed time', () {
    test('running timer follows the server clock', () {
      expect(
        elapsedMs(status: TimerStatus.running, startedAtMs: 1000, accumulatedMs: 0, nowMs: 61000),
        60000,
      );
    });

    test('paused timer does not grow', () {
      expect(
        elapsedMs(status: TimerStatus.paused, startedAtMs: null, accumulatedMs: 45000, nowMs: 999999),
        45000,
      );
    });

    test('remaining never goes below zero', () {
      expect(remainingMs(elapsed: 10, targetMs: 5), 0);
      expect(remainingMs(elapsed: 0, targetMs: 5), 5);
    });

    test('pomodoro switches to break after focus', () {
      final PomodoroPhase phase = pomodoroPhase(elapsedMs: 26 * 60 * 1000, focusMs: 25 * 60 * 1000, breakMs: 5 * 60 * 1000);
      expect(phase.isBreak, isTrue);
    });

    test('anti cheat pauses after the limit', () {
      expect(shouldAutoPause(backgroundedAtMs: 0, nowMs: 61000, limitSeconds: 60), isTrue);
      expect(shouldAutoPause(backgroundedAtMs: 0, nowMs: 59000, limitSeconds: 60), isFalse);
      expect(shouldAutoPause(backgroundedAtMs: 0, nowMs: 999999, limitSeconds: 0), isFalse);
    });

    test('offline segment sums seconds', () {
      const OfflineSegment segment = OfflineSegment(
        clientId: 'abc12345',
        startedAtMs: 1000,
        endedAtMs: 61000,
        mode: TimerMode.stopwatch,
      );
      expect(segment.seconds, 60);
      expect(segment.toSyncJson()['clientId'], 'abc12345');
    });
  });

  group('formatting', () {
    test('clock pads to hours', () {
      expect(DurationFormat.clock(3725000), '01:02:05');
      expect(DurationFormat.clock(-50), '00:00:00');
    });

    test('compact is readable', () {
      expect(DurationFormat.compact(0), '0m');
      expect(DurationFormat.compact(3720), '1h 2m');
      expect(DurationFormat.compact(125), '2m');
      expect(DurationFormat.compact(9), '9s');
    });
  });

  group('local dates', () {
    test('date key round trip', () {
      expect(LocalDate.key(DateTime(2026, 3, 7)), '2026-03-07');
      expect(LocalDate.shift('2026-03-01', -1), '2026-02-28');
      expect(LocalDate.daysBetween('2026-03-01', '2026-03-11'), 10);
    });
  });

  group('server clock', () {
    test('skew is applied', () {
      final ServerClock clock = ServerClock();
      final int server = DateTime.now().millisecondsSinceEpoch + 5000;
      clock.sync(server);
      expect((clock.nowMs - server).abs() < 1000, isTrue);
      expect(clock.elapsedFor(startedAtMs: server, accumulatedMs: 0, running: true) < 1000, isTrue);
    });
  });
}
