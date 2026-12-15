import 'package:flutter/material.dart';
import '../../../core/platform/app_blocker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_utils.dart';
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
  int _countdownMinutes = 60;

  Future<void> _setCountdownTime() async {
    final TextEditingController h = TextEditingController(text: (_countdownMinutes ~/ 60).toString());
    final TextEditingController m = TextEditingController(text: (_countdownMinutes % 60).toString());
    final TextEditingController s = TextEditingController(text: '0');
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Countdown time'),
        content: Row(
          children: <Widget>[
            Expanded(child: TextField(controller: h, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'h'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: m, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'm'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: s, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 's'))),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Set')),
        ],
      ),
    );
    if (ok != true) return;
    final int hours = int.tryParse(h.text) ?? 0;
    final int mins = int.tryParse(m.text) ?? 0;
    final int secs = int.tryParse(s.text) ?? 0;
    final int total = hours * 60 + mins + (secs > 0 ? 1 : 0);
    setState(() => _countdownMinutes = total < 1 ? 1 : total);
  }

  Future<void> _openMenu() async {
    final RenderBox button = context.findRenderObject() as RenderBox;
    final Offset offset = button.localToGlobal(Offset.zero);
    final String? choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(offset.dx, offset.dy + 56, offset.dx + 200, offset.dy + 300),
      items: const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'settings', child: Text('Settings')),
        PopupMenuItem<String>(value: 'goal', child: Text('Daily goal')),
        PopupMenuItem<String>(value: 'export', child: Text('Export CSV')),
        PopupMenuItem<String>(value: 'testalarm', child: Text('Test alarm call')),
        PopupMenuItem<String>(value: 'alarmtone', child: Text('Alarm tone')),
        PopupMenuItem<String>(value: 'allowedapps', child: Text('Allowed apps')),
        PopupMenuItem<String>(value: 'about', child: Text('About')),
      ],
    );
    if (!mounted || choice == null) return;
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$choice: coming soon')));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(timerControllerProvider, (prev, next) {
      if (prev?.snapshot != null && next.snapshot == null) {
        AppBlocker.stop();
      }
    });
    final TimerUiState state = ref.watch(timerControllerProvider);
    final AsyncValue<List<Subject>> subjects = ref.watch(subjectsProvider);
    final AsyncValue<StatsSummary> stats = ref.watch(statsSummaryProvider);
    final AsyncValue<List<TaskItem>> tasks = ref.watch(tasksProvider);
    final ThemeData theme = Theme.of(context);
    final ServerClock clock = ref.watch(socketServiceProvider).clock;

    final TimerSnapshot? snapshot = state.snapshot;
    final int elapsed = snapshot?.elapsedMsAt(clock.nowMs) ?? 0;
    final bool running = snapshot?.isRunning ?? false;
    final String mainLabel;
    if (snapshot?.mode == TimerMode.countdown && snapshot != null) {
      mainLabel = DurationFormat.clock(remainingMs(elapsed: elapsed, targetMs: snapshot.targetMs()));
    } else if (snapshot?.mode == TimerMode.pomodoro && snapshot != null) {
      final PomodoroPhase phase = pomodoroPhase(
        elapsedMs: elapsed,
        focusMs: 25 * 60 * 1000,
        breakMs: 5 * 60 * 1000,
      );
      mainLabel = DurationFormat.clock(phase.remainingMs);
    } else {
      mainLabel = DurationFormat.clock(elapsed);
    }

    final int totalSeconds = stats.valueOrNull?.todaySeconds ?? 0;
    final List<SubjectSlice> subjectSlices = stats.valueOrNull?.subjects ?? const <SubjectSlice>[];
    final List<Subject> subjectRows = subjects.valueOrNull ?? const <Subject>[];
    final List<TaskItem> taskRows = tasks.valueOrNull ?? const <TaskItem>[];

    String hoursForSubject(String? subjectId, String name) {
      for (final SubjectSlice s in subjectSlices) {
        if (subjectId != null && s.name == name) {
          return DurationFormat.compact(s.seconds);
        }
      }
      // match by name only
      for (final SubjectSlice s in subjectSlices) {
        if (s.name == name) return DurationFormat.compact(s.seconds);
      }
      return '0m';
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Menu',
          icon: const Icon(Icons.menu),
          onPressed: _openMenu,
        ),
        title: const Text('StudySync'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Hidden chat',
            icon: const Icon(Icons.lock_outline),
            onPressed: () => context.push('/focus'),
          ),
          IconButton(
            tooltip: 'Subjects',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => context.push('/subjects'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: <Widget>[
            // Total studied hours
            Text('TOTAL STUDIED', style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Text(
              DurationFormat.compact(totalSeconds),
              style: theme.textTheme.displayLarge,
            ),
            const SizedBox(height: 16),
            // Running indicator
            Text('NOW', style: theme.textTheme.labelSmall),
            const SizedBox(height: 4),
            Text(
              snapshot == null
                  ? 'None'
                  : '${snapshot.mode.name[0].toUpperCase()}${snapshot.mode.name.substring(1)} · $mainLabel',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 20),
            // Subject rows
            ...subjectRows.map((Subject s) {
              final List<TaskItem> todos = taskRows
                  .where((TaskItem t) => t.subjectId == s.id)
                  .toList();
              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(width: 12, height: 12, decoration: BoxDecoration(color: _hex(s.color), shape: BoxShape.circle)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(s.name, style: theme.textTheme.titleLarge)),
                        Text(hoursForSubject(s.id, s.name), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (todos.isEmpty)
                      Text('No todos today', style: theme.textTheme.bodyMedium)
                    else
                      ...todos.map((TaskItem t) => CheckboxListTile(
                            value: t.done,
                            onChanged: (bool? v) async {
                              await ref.read(planRepositoryProvider).toggleTask(t.id, v ?? false);
                              ref.invalidate(tasksProvider);
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              t.title,
                              style: TextStyle(
                                decoration: t.done ? TextDecoration.lineThrough : null,
                                color: t.done ? theme.colorScheme.secondary : theme.colorScheme.onSurface,
                              ),
                            ),
                          )),
                  ],
                ),
              );
            }),
            if (subjectRows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('No subjects yet. Add one from the menu at the top.', style: theme.textTheme.bodyMedium),
              ),
            const SizedBox(height: 8),
            // Mode selector
            Row(
              children: <Widget>[
                _modeButton(ref, theme, 'Stopwatch', TimerMode.stopwatch, state),
                const SizedBox(width: 8),
                _modeButton(ref, theme, 'Countdown', TimerMode.countdown, state),
                const SizedBox(width: 8),
                _modeButton(ref, theme, 'Pomodoro', TimerMode.pomodoro, state),
              ],
            ),
            const SizedBox(height: 12),
            if (state.mode == TimerMode.countdown && snapshot == null) ...<Widget>[
              OutlinedButton(
                onPressed: _setCountdownTime,
                child: Text('Set time: ${_countdownMinutes ~/ 60}h ${_countdownMinutes % 60}m'),
              ),
              const SizedBox(height: 12),
            ],
            // Subject picker (chips)
            subjects.when(
              loading: () => const SizedBox(height: 40),
              error: (Object e, StackTrace s) => Text('$e', style: theme.textTheme.bodyMedium),
              data: (List<Subject> rows) {
                final String? current = state.subjectId ?? snapshot?.subjectId;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    ...rows.map((Subject s) => ChoiceChip(
                          label: Text(s.name),
                          avatar: CircleAvatar(radius: 5, backgroundColor: _hex(s.color)),
                          selected: s.id == current,
                          showCheckmark: false,
                          onSelected: (_) {
                            if (snapshot != null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Stop the timer to change the subject.')),
                              );
                              return;
                            }
                            ref.read(timerControllerProvider.notifier).selectSubject(s.id);
                            ref.read(timerControllerProvider.notifier).start(
                              subjectId: s.id,
                              mode: state.mode,
                              targetMinutes: state.mode == TimerMode.countdown ? _countdownMinutes : 0,
                            );
                            AppBlocker.start();
                          },
                        )),
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(rows.isEmpty ? 'Add subject' : 'Subjects'),
                      onPressed: () => context.push('/subjects'),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            // Pause / Resume + Stop
            Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      final TimerController c = ref.read(timerControllerProvider.notifier);
                      if (snapshot == null) {
                        c.start(
                          subjectId: state.subjectId,
                          mode: state.mode,
                          targetMinutes: state.mode == TimerMode.countdown ? _countdownMinutes : 0,
                        );
                        AppBlocker.start();
                      } else if (running) {
                        c.togglePause();
                      } else {
                        c.togglePause();
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        snapshot == null ? 'Start' : (running ? 'Pause' : 'Resume'),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                if (snapshot != null) ...<Widget>[
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 64,
                    height: 64,
                    child: OutlinedButton(
                      onPressed: () {
                        ref.read(timerControllerProvider.notifier).stop();
                        AppBlocker.stop();
                      },
                      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                      child: const Icon(Icons.stop_rounded),
                    ),
                  ),
                ],
              ],
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(state.error!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }

  Widget _modeButton(WidgetRef ref, ThemeData theme, String label, TimerMode mode, TimerUiState state) {
    final bool active = state.mode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => ref.read(timerControllerProvider.notifier).setMode(
              mode,
              targetMinutes: mode == TimerMode.countdown ? _countdownMinutes : 0,
            ),
        child: AnimatedContainer(
          duration: AppTheme.motion,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: active ? theme.colorScheme.onSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: active ? theme.colorScheme.surface : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  Color _hex(String value) {
    final String clean = value.replaceFirst('#', '');
    return Color(int.parse('FF$clean', radix: 16));
  }
}
