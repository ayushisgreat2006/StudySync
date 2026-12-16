import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studysync/core/network/api_client.dart';
import 'package:studysync/features/timer/application/timer_controller.dart';
import 'package:studysync/features/timer/data/timer_repository.dart';
import 'package:studysync/features/timer/domain/timer_math.dart';

class _Api extends Fake implements ApiClient {
  final requests = <(String, Object?)>[];
  final response = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> get(String path,
          {Map<String, dynamic>? query}) async =>
      {
        'timer': {
          'id': '123456789012345678901234',
          'startedAt': DateTime.now().toUtc().toIso8601String()
        },
      };

  @override
  Future<Map<String, dynamic>> post(String path, {Object? body}) {
    requests.add((path, body));
    return response.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Stop clears immediately and retries the same timestamp after restart',
      () async {
    final api = _Api();
    final repo = TimerRepository(api, 'alice');
    ProviderContainer open(TimerRepository repository) => ProviderContainer(
        overrides: [timerRepositoryProvider.overrideWithValue(repository)]);
    final first = open(repo);
    final ctrl = first.read(timerControllerProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    expect(first.read(timerControllerProvider).hasTimer, isTrue);
    final stopped = ctrl.stop();
    expect(first.read(timerControllerProvider).hasTimer, isFalse);
    await stopped;
    await ctrl.stop();
    await Future<void>.delayed(Duration.zero);
    expect(api.requests.single.$1, '/timer/stop');
    expect(first.read(timerControllerProvider).queued, 1);
    api.response.completeError(ApiException(0, 'offline', 'No internet'));
    await Future<void>.delayed(Duration.zero);
    first.dispose();
    expect((await TimerRepository(api, 'bob').restore()).$2, isEmpty);
    final retry = _Api();
    final second = open(TimerRepository(retry, 'alice'));
    addTearDown(second.dispose);
    second.read(timerControllerProvider);
    await Future<void>.delayed(Duration.zero);
    expect(retry.requests.single.$2, api.requests.single.$2);
    expect(second.read(timerControllerProvider).hasTimer, isFalse);
    retry.response.complete({'ok': true});
    await Future<void>.delayed(Duration.zero);
    expect(second.read(timerControllerProvider).queued, 0);
    expect((await repo.restore()).$2, isEmpty);
  });

  test('local paused timer restores and syncs only studied time', () async {
    final api = _Api();
    final repo = TimerRepository(api, 'alice');
    const timer = TimerSnapshot(
        id: 'local-12345',
        mode: TimerMode.stopwatch,
        status: TimerStatus.paused,
        subjectId: 'math',
        startedAtMs: null,
        pausedAtMs: 50000,
        accumulatedMs: 12000,
        targetMinutes: 0);
    await repo.save(timer);
    expect((await repo.restore()).$1?.isPaused, isTrue);
    await repo.save(timer, stoppedAt: 80000);
    expect((await repo.restore()).$1, isNull);
    api.response.complete({'ok': true});
    await repo.syncStop(timer.id, 80000);
    expect(api.requests.single.$1, '/timer/sync');
    expect(api.requests.single.$2, {
      'subjectId': 'math',
      'startedAtMs': 38000,
      'endedAtMs': 50000,
      'clientId': timer.id,
      'mode': 'stopwatch'
    });
  });
}
