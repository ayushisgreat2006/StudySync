import 'package:flutter/material.dart';
import '../../../core/platform/app_blocker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_utils.dart';
import '../../auth/presentation/account_dialog.dart';
import '../../plan/data/plan_repository.dart';
import '../../stats/data/stats_repository.dart';
import '../../subjects/data/subject_repository.dart';
import '../application/timer_controller.dart';
import '../domain/timer_math.dart';

class TimerScreen extends ConsumerStatefulWidget {
  const TimerScreen({super.key});

  @override
  ConsumerState<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends ConsumerState<TimerScreen> {
  bool _busy = false;
  int _countdownMinutes = 60;

  Future<void> _setCountdownTime() async {
    final TextEditingController h =
        TextEditingController(text: (_countdownMinutes ~/ 60).toString());
    final TextEditingController m =
        TextEditingController(text: (_countdownMinutes % 60).toString());
    final TextEditingController s = TextEditingController(text: '0');
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Countdown time'),
        content: Row(
          children: <Widget>[
            Expanded(
                child: TextField(
                    controller: h,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'h'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: m,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'm'))),
            const SizedBox(width: 8),
            Expanded(
                child: TextField(
                    controller: s,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 's'))),
          ],
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Set')),
        ],
      ),
    );
    if (ok != true) return;
    final int hours = int.tryParse(h.text) ?? 0;
    final int mins = int.tryParse(m.text) ?? 0;
    final int secs = int.tryParse(s.text) ?? 0;
    final int total = hours * 60 + mins + (secs > 0 ? 1 : 0);
    setState(() => _countdownMinutes = total.clamp(1, 1440));
  }

  Future<void> _openMenu() async {
    final RenderBox button = context.findRenderObject() as RenderBox;
    final Offset offset = button.localToGlobal(Offset.zero);
    final String? choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
          offset.dx, offset.dy + 56, offset.dx + 200, offset.dy + 300),
      items: const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'profile', child: Text('Edit profile')),
        PopupMenuItem<String>(value: 'goal', child: Text('Daily study goal')),
        PopupMenuItem<String>(value: 'appearance', child: Text('Appearance')),
        PopupMenuItem<String>(value: 'testalarm', child: Text('Test alarm')),
        PopupMenuItem<String>(
            value: 'alarmtone', child: Text('Set alarm tone')),
        PopupMenuItem<String>(
            value: 'allowedapps', child: Text('Allowed apps')),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'profile' || choice == 'goal') {
      return editAccount(context, ref, goal: choice == 'goal');
    }
    if (choice == 'appearance') return chooseTheme(context, ref);
    if (choice == 'testalarm') {
      if (mounted) context.push('/alarm-call');
      return;
    }
    if (choice == 'alarmtone') {
      if (mounted) context.push('/alarm-settings');
      return;
    }
    if (choice == 'allowedapps') {
      if (mounted) context.push('/allowed-apps');
      return;
    }
  }

  Future<void> _addTask(Subject subject) async {
    var title = '';
    final value = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              scrollable: true,
              title: Text('Today · ${subject.name}'),
              content: TextField(
                  autofocus: true,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'New to-do'),
                  onChanged: (v) => title = v.trim(),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
                  }),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () {
                      if (title.isNotEmpty) Navigator.pop(ctx, title);
                    },
                    child: const Text('Add')),
              ],
            ));
    if (!mounted || value == null) return;
    await _changeTask((repo) => repo.addTask(value, subjectId: subject.id));
  }

  Future<void> _changeTask(Future<void> Function(PlanRepository) action) async {
    try {
      await action(ref.read(planRepositoryProvider));
      if (mounted) ref.invalidate(tasksProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not update task. $e')));
      }
    }
  }

  Widget _task(TaskItem task) => CheckboxListTile(
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        value: task.done,
        title: Text(task.title,
            style: TextStyle(
                decoration: task.done ? TextDecoration.lineThrough : null)),
        onChanged: (v) =>
            _changeTask((repo) => repo.toggleTask(task.id, v ?? false)),
      );

  Future<void> _control({String? subject, bool stop = false}) async {
    if (_busy) return;
    final state = ref.read(timerControllerProvider);
    final control = ref.read(timerControllerProvider.notifier);
    setState(() => _busy = true);
    try {
      if (stop) {
        await control.stop();
      } else if (state.hasTimer) {
        await control.togglePause();
      } else {
        await control.start(
            subjectId: subject,
            mode: state.mode,
            targetMinutes:
                state.mode == TimerMode.countdown ? _countdownMinutes : 0);
        if (mounted && ref.read(timerControllerProvider).hasTimer) {
          AppBlocker.start();
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final queued = ref.watch(timerControllerProvider.select((s) => s.queued));
    ref.listen(timerControllerProvider.select((s) => s.queued), (prev, next) {
      if ((prev ?? 0) > 0 && next == 0) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Study time synced')));
      }
    });
    ref.listen(timerControllerProvider.select((s) => s.hasTimer), (prev, next) {
      if (prev == true && !next) {
        AppBlocker.stop();
      }
    });
    final (snap, loading, error, selected) = ref.watch(timerControllerProvider
        .select((s) => (s.snapshot, s.loading, s.error, s.mode)));
    final mode = snap?.mode ?? selected;
    final subjects = ref.watch(subjectsProvider);
    final stats = ref.watch(statsSummaryProvider);
    final tasks = ref.watch(tasksProvider);
    final grouped = <String, List<TaskItem>>{};
    for (final task in tasks.valueOrNull ?? const <TaskItem>[]) {
      if (task.subjectId != null) (grouped[task.subjectId!] ??= []).add(task);
    }
    final rows = subjects.valueOrNull ?? const <Subject>[];
    final times = {
      for (final s in stats.valueOrNull?.subjects ?? const <SubjectSlice>[])
        s.subjectId: s.todaySeconds
    };
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = Color.alphaBlend(
        colors.primary.withValues(alpha: 0.09), colors.surface);
    final ready = !loading && !_busy;
    final running = snap?.isRunning ?? false;
    final label = switch (mode) {
      TimerMode.stopwatch => 'Stopwatch',
      TimerMode.countdown => 'Countdown',
      TimerMode.pomodoro => 'Pomodoro'
    };
    const digits = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    Widget live(Widget Function(int) builder) =>
        Consumer(builder: (context, ref, _) {
          ref.watch(timerControllerProvider.select((s) => s.tick));
          return builder(
              snap?.elapsedMsAt(ref.read(socketServiceProvider).clock.nowMs) ??
                  0);
        });
    Widget retry(String label, VoidCallback action) => TextButton.icon(
        onPressed: action, icon: const Icon(Icons.refresh), label: Text(label));
    return DefaultTabController(
        length: 2,
        child: Scaffold(
            appBar: AppBar(
                backgroundColor: tint,
                scrolledUnderElevation: 0,
                leading: IconButton(
                    tooltip: 'Menu',
                    icon: const Icon(Icons.menu_rounded),
                    onPressed: _openMenu),
                centerTitle: true,
                title: Text('StudySync', style: theme.textTheme.titleMedium),
                actions: [
                  IconButton(
                      tooltip: 'Focus',
                      onPressed: () => context.push('/focus'),
                      icon: const Icon(Icons.lock_outline_rounded, size: 21))
                ]),
            body: Column(children: [
              Container(
                  width: double.infinity,
                  color: tint,
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
                  child: Column(children: [
                    Text(
                        queued > 0
                            ? 'Saved on device · Sync pending'
                            : snap?.id.startsWith('local-') == true
                                ? 'TODAY · ON DEVICE'
                                : 'TODAY',
                        style: theme.textTheme.labelSmall),
                    live((elapsed) {
                      final total =
                          (stats.valueOrNull?.todaySeconds ?? 0) * 1000 +
                              elapsed;
                      final goal = (stats.valueOrNull?.goalSeconds ?? 0) * 1000;
                      final phase = pomodoroPhase(
                          elapsedMs: elapsed,
                          focusMs: 1500000,
                          breakMs: 300000);
                      final value = switch (mode) {
                        TimerMode.stopwatch => elapsed,
                        TimerMode.countdown => remainingMs(
                            elapsed: elapsed,
                            targetMs:
                                snap?.targetMs() ?? _countdownMinutes * 60000),
                        TimerMode.pomodoro => phase.remainingMs
                      };
                      return Column(children: [
                        FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(DurationFormat.clock(total),
                                style: digits.copyWith(
                                    fontSize: 60,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -2,
                                    color: colors.onSurface))),
                        if (goal > 0)
                          SizedBox(
                              width: 210,
                              child: LinearProgressIndicator(
                                  value: (total / goal).clamp(0, 1),
                                  minHeight: 4,
                                  borderRadius: BorderRadius.circular(4),
                                  backgroundColor:
                                      colors.primary.withValues(alpha: .14))),
                        const SizedBox(height: 6),
                        if (snap != null)
                          Text(
                              '${running ? mode == TimerMode.pomodoro && phase.isBreak ? "Break" : label : "Paused"}  ·  ${DurationFormat.clock(value)}',
                              style: digits)
                        else if (goal > 0)
                          Text('Goal  ${DurationFormat.compact(goal ~/ 1000)}',
                              style: theme.textTheme.bodySmall),
                      ]);
                    }),
                    const SizedBox(height: 6),
                    Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (snap == null) ...[
                            PopupMenuButton<TimerMode>(
                                initialValue: mode,
                                tooltip: 'Timer mode',
                                onSelected: (m) => ref
                                    .read(timerControllerProvider.notifier)
                                    .setMode(m),
                                itemBuilder: (_) => [
                                      for (final m in TimerMode.values)
                                        PopupMenuItem(
                                            value: m,
                                            child: Text(
                                                m.name[0].toUpperCase() +
                                                    m.name.substring(1)))
                                    ],
                                child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(label),
                                          const Icon(Icons.expand_more)
                                        ]))),
                            if (mode == TimerMode.countdown)
                              TextButton(
                                  onPressed: _setCountdownTime,
                                  child: Text('${_countdownMinutes}m')),
                          ],
                          const SizedBox(width: 10),
                          FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 42),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16)),
                              onPressed: ready ? () => _control() : null,
                              icon: Icon(running
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded),
                              label: Text(snap == null
                                  ? 'Start'
                                  : running
                                      ? 'Pause'
                                      : 'Resume')),
                          if (snap != null)
                            IconButton(
                                tooltip: 'Finish session',
                                onPressed:
                                    ready ? () => _control(stop: true) : null,
                                icon: const Icon(Icons.stop_circle_outlined)),
                        ]),
                  ])),
              if (_busy || loading) const LinearProgressIndicator(minHeight: 2),
              if (error != null)
                Text(error, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (stats.hasError)
                retry(
                    'Retry totals', () => ref.invalidate(statsSummaryProvider)),
              const TabBar(tabs: [Tab(text: 'Subjects'), Tab(text: 'To-do')]),
              Expanded(
                  child: TabBarView(children: [
                ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: rows.length + 1,
                    itemBuilder: (context, i) {
                      if (i == rows.length) {
                        if (subjects.isLoading) {
                          return const LinearProgressIndicator();
                        }
                        if (subjects.hasError) {
                          return retry('Retry subjects',
                              () => ref.invalidate(subjectsProvider));
                        }
                        return ListTile(
                            leading: const Icon(Icons.add),
                            title: Text('Manage subjects',
                                style: TextStyle(color: colors.primary)),
                            onTap: () => context.push('/subjects'));
                      }
                      final s = rows[i];
                      final active = snap != null && snap.subjectId == s.id;
                      final color = Color(int.tryParse(
                              'FF${s.color.replaceFirst("#", "")}',
                              radix: 16) ??
                          0xff008772);
                      final saved = (times[s.id] ?? 0) * 1000;
                      Widget time(int ms) => Text(
                          DurationFormat.clock(saved + ms),
                          style: digits.copyWith(
                              color: active ? colors.primary : colors.secondary,
                              fontWeight:
                                  active ? FontWeight.bold : FontWeight.w500));
                      return Column(children: [
                        Dismissible(
                            key: ValueKey(s.id),
                            dismissThresholds: const {
                              DismissDirection.startToEnd: .22,
                              DismissDirection.endToStart: .22
                            },
                            background: Container(
                                color: colors.primaryContainer,
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.only(left: 20),
                                child: const Icon(Icons.add_task)),
                            secondaryBackground: Container(
                                color: tint,
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                child: const Icon(Icons.checklist)),
                            confirmDismiss: (direction) async {
                              if (direction == DismissDirection.startToEnd) {
                                await _addTask(s);
                              } else {
                                DefaultTabController.of(context).animateTo(1);
                              }
                              return false;
                            },
                            child: Material(
                                color: colors.surface,
                                child: ListTile(
                                    contentPadding: const EdgeInsets.only(
                                        left: 16, right: 4),
                                    minTileHeight: 62,
                                    tileColor: active ? tint : null,
                                    leading: CircleAvatar(
                                        radius: 17,
                                        backgroundColor: color,
                                        foregroundColor:
                                            color.computeLuminance() > .45
                                                ? Colors.black
                                                : Colors.white,
                                        child: Icon(active && running
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded)),
                                    title: Text(s.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600)),
                                    trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          active ? live(time) : time(0),
                                          IconButton(
                                              tooltip:
                                                  'Add to-do for ${s.name}',
                                              icon: const Icon(Icons.add_task,
                                                  size: 20),
                                              onPressed: () => _addTask(s))
                                        ]),
                                    onTap: !ready
                                        ? null
                                        : () {
                                            if (snap != null && !active) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(const SnackBar(
                                                      content: Text(
                                                          'Finish the current session to switch subjects.')));
                                            } else {
                                              _control(subject: s.id);
                                            }
                                          }))),
                        for (final task in grouped[s.id] ?? const <TaskItem>[])
                          Padding(
                              padding: const EdgeInsets.only(left: 36),
                              child: _task(task)),
                      ]);
                    }),
                tasks.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (_, __) => Center(
                        child: retry('Retry tasks',
                            () => ref.invalidate(tasksProvider))),
                    data: (items) => ListView.builder(
                        itemCount: items.length + 1,
                        itemBuilder: (context, i) {
                          if (i == items.length) {
                            return ListTile(
                                leading: const Icon(Icons.add),
                                title: const Text('Manage tasks'),
                                onTap: () => context.go('/plan'));
                          }
                          return _task(items[i]);
                        })),
              ])),
            ])));
  }
}
