import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studysync/core/theme/app_theme.dart';
import 'package:studysync/features/chat/application/chat_controller.dart';
import 'package:studysync/features/chat/data/chat_crypto.dart';
import 'package:studysync/features/chat/data/chat_repository.dart';
import 'package:studysync/features/plan/data/plan_repository.dart';
import 'package:studysync/features/stats/data/stats_repository.dart';
import 'package:studysync/features/subjects/data/subject_repository.dart';
import 'package:studysync/features/timer/data/timer_repository.dart';
import 'package:studysync/features/timer/domain/timer_math.dart';
import 'package:studysync/features/timer/presentation/timer_screen.dart';

class _PlanRepo extends Fake implements PlanRepository {
  String? subject;
  String? task;
  @override
  Future<void> addTask(String title, {String? subjectId}) async {
    task = title;
    subject = subjectId;
  }
}

class _TimerRepo extends Fake implements TimerRepository {
  @override
  Future<(TimerSnapshot?, int)> active() async =>
      (null, DateTime.now().millisecondsSinceEpoch);
  @override
  Future<(TimerSnapshot?, Map<String, int>)> restore() async =>
      (null, <String, int>{});
  @override
  Future<void> cacheActive(TimerSnapshot? timer) async {}
  @override
  Future<void> save(TimerSnapshot timer, {int? stoppedAt}) async {}
  @override
  Future<TimerSnapshot?> start(
          {required TimerMode mode,
          required String? subjectId,
          required int targetMinutes,
          int focusMinutes = 25,
          int breakMinutes = 5,
          int rounds = 4}) async =>
      TimerSnapshot(
          id: 'one',
          status: TimerStatus.running,
          mode: mode,
          startedAtMs: DateTime.now().millisecondsSinceEpoch,
          accumulatedMs: 0,
          targetMinutes: 0,
          subjectId: subjectId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('device boxes survive restart, reject wrong context and unrelated keys',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final a = ChatCrypto(), b = ChatCrypto(), c = ChatCrypto();
    await a.initialize('a');
    await b.initialize('b');
    await c.initialize('c');
    final msg = a.sealFor(b.publicKey, 'device', 'pair', 'client', 'hello 👋');
    final cipher = msg['ciphertext'] as String;
    final restored = ChatCrypto();
    await restored.initialize('b');
    expect(restored.openBox(a.publicKey, cipher, 'pair', 'client'), 'hello 👋');
    expect(() => b.openBox(a.publicKey, cipher, 'other', 'client'),
        throwsFormatException);
    expect(() => c.openBox(a.publicKey, cipher, 'pair', 'client'),
        throwsA(anything));
  });
  test('echo replaces optimistic item once and retains unrelated pending sends',
      () {
    ChatMessage message(String client, String id) => ChatMessage(
        id: id,
        clientId: client,
        senderId: 'me',
        createdAt: DateTime(2026),
        pending: id == client);
    final pending = [message('a', 'a'), message('b', 'b')];
    final merged =
        mergeMessages(pending, [message('a', 'server')], reset: true);
    expect(merged.map((m) => m.id), unorderedEquals(['server', 'b']));
  });
  test('appearance restores and defaults to system', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(readTheme(prefs), ThemeMode.system);
    await prefs.setString('appearance', 'dark');
    expect(readTheme(prefs), ThemeMode.dark);
  });
  for (final mode in [Brightness.light, Brightness.dark]) {
    testWidgets('compact $mode timer tracks today and starts a subject',
        (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final plan = _PlanRepo();
      await tester.pumpWidget(ProviderScope(
          overrides: [
            planRepositoryProvider.overrideWithValue(plan),
            timerRepositoryProvider.overrideWithValue(_TimerRepo()),
            subjectsProvider.overrideWith((ref) async => const [
                  Subject(
                      id: 'math',
                      name: 'Mathematics',
                      color: '#227799',
                      icon: 'book')
                ]),
            statsSummaryProvider.overrideWith((ref) async => const StatsSummary(
                    todaySeconds: 3600,
                    goalSeconds: 7200,
                    week: [],
                    subjects: [
                      SubjectSlice(
                          subjectId: 'math',
                          name: 'Mathematics',
                          color: '#227799',
                          seconds: 99999,
                          todaySeconds: 120)
                    ])),
            tasksProvider.overrideWith((ref) async => const [
                  TaskItem(id: 'x', title: 'Practice', done: false, order: 0)
                ]),
          ],
          child: MaterialApp(
              theme:
                  mode == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
              home: const TimerScreen())));
      await tester.pumpAndSettle();
      expect(find.text('01:00:00'), findsOneWidget);
      expect(find.text('00:02:00'), findsOneWidget);
      await tester.drag(find.text('Mathematics'), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(find.text('Today · Mathematics'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Revise matrices');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(plan.subject, 'math');
      expect(plan.task, 'Revise matrices');
      await tester.tap(find.text('Mathematics'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Pause'), findsOneWidget);
      await tester.tap(find.text('To-do'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Practice'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
