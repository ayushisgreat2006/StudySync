import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/time_utils.dart';
import '../data/plan_repository.dart';

class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  final TextEditingController _taskInput = TextEditingController();

  @override
  void dispose() {
    _taskInput.dispose();
    super.dispose();
  }

  Future<void> _addTask() async {
    final String title = _taskInput.text.trim();
    if (title.isEmpty) return;
    _taskInput.clear();
    await ref.read(planRepositoryProvider).addTask(title);
    ref.invalidate(tasksProvider);
  }

  Future<void> _addExam() async {
    final TextEditingController title = TextEditingController();
    DateTime picked = DateTime.now().add(const Duration(days: 14));
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) => AlertDialog(
          title: const Text('New exam'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Title')),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () async {
                  final DateTime? chosen = await showDatePicker(
                    context: context,
                    initialDate: picked,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 1000)),
                  );
                  if (chosen != null) setState(() => picked = chosen);
                },
                child: Text('Date: ${LocalDate.key(picked)}'),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true && title.text.trim().isNotEmpty) {
      await ref.read(planRepositoryProvider).addExam(title: title.text.trim(), dateKey: LocalDate.key(picked));
      ref.invalidate(examsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<TaskItem>> tasks = ref.watch(tasksProvider);
    final AsyncValue<List<ExamItem>> exams = ref.watch(examsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plan'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Subjects',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => context.push('/subjects'),
          ),
          IconButton(
            tooltip: 'Carry over yesterday',
            icon: const Icon(Icons.redo),
            onPressed: () async {
              final int created = await ref.read(planRepositoryProvider).carryOver();
              ref.invalidate(tasksProvider);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(created == 0 ? 'Nothing to carry over' : '$created task(s) moved')),
                );
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: <Widget>[
            Text('TODAY', style: theme.textTheme.labelSmall),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _taskInput,
                    onSubmitted: (_) => _addTask(),
                    decoration: const InputDecoration(hintText: 'Add a task'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 58,
                  width: 58,
                  child: FilledButton(
                    onPressed: _addTask,
                    style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                    child: const Icon(Icons.add),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            tasks.when(
              loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              error: (Object e, StackTrace s) => Text('$e', style: theme.textTheme.bodyMedium),
              data: (List<TaskItem> rows) {
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text('No tasks yet. Add one above.', style: theme.textTheme.bodyMedium),
                  );
                }
                return ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: rows.length,
                  onReorder: (int from, int to) async {
                    final List<TaskItem> copy = <TaskItem>[...rows];
                    if (to > from) to -= 1;
                    final TaskItem moved = copy.removeAt(from);
                    copy.insert(to, moved);
                    await ref.read(planRepositoryProvider).reorder(
                          LocalDate.today(),
                          copy.map((TaskItem t) => t.id).toList(),
                        );
                    ref.invalidate(tasksProvider);
                  },
                  itemBuilder: (BuildContext context, int index) {
                    final TaskItem t = rows[index];
                    return Dismissible(
                      key: ValueKey<String>(t.id),
                      direction: DismissDirection.endToStart,
                      onDismissed: (_) async {
                        await ref.read(planRepositoryProvider).deleteTask(t.id);
                        ref.invalidate(tasksProvider);
                      },
                      background: const Align(
                        alignment: Alignment.centerRight,
                        child: Padding(padding: EdgeInsets.only(right: 12), child: Icon(Icons.delete_outline)),
                      ),
                      child: CheckboxListTile(
                        value: t.done,
                        onChanged: (bool? v) async {
                          await ref.read(planRepositoryProvider).toggleTask(t.id, v ?? false);
                          ref.invalidate(tasksProvider);
                        },
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          t.title,
                          style: TextStyle(
                            fontSize: 16,
                            decoration: t.done ? TextDecoration.lineThrough : null,
                            color: t.done ? theme.colorScheme.secondary : theme.colorScheme.onSurface,
                          ),
                        ),
                        subtitle: t.carriedFrom != null
                            ? Text('carried from ${t.carriedFrom}', style: theme.textTheme.bodyMedium)
                            : null,
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                    );
                  },
                );
              },
            ),
            const SizedBox(height: 32),
            Row(
              children: <Widget>[
                Text('EXAMS', style: theme.textTheme.labelSmall),
                const Spacer(),
                TextButton.icon(onPressed: _addExam, icon: const Icon(Icons.add, size: 18), label: const Text('Add')),
              ],
            ),
            exams.when(
              loading: () => const SizedBox(height: 40),
              error: (Object e, StackTrace s) => Text('$e', style: theme.textTheme.bodyMedium),
              data: (List<ExamItem> rows) => Column(
                children: rows.map((ExamItem e) {
                  final String dday = e.daysLeft == 0 ? 'D-DAY' : 'D-${e.daysLeft}';
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(e.title, style: theme.textTheme.titleLarge),
                    subtitle: Text(e.dateKey, style: theme.textTheme.bodyMedium),
                    trailing: Text(dday, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
