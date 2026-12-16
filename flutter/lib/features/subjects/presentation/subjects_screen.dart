import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/subject_repository.dart';

/// Lets the user keep their own subject list, which the timer then uses.
class SubjectsScreen extends ConsumerStatefulWidget {
  const SubjectsScreen({super.key});

  @override
  ConsumerState<SubjectsScreen> createState() => _SubjectsScreenState();
}

class _SubjectsScreenState extends ConsumerState<SubjectsScreen> {
  static const List<String> _palette = <String>[
    '#298D79',
    '#FF4D4D',
    '#FF9F1C',
    '#FFD166',
    '#06D6A0',
    '#4CC9F0',
    '#7B61FF',
    '#F15BB5',
  ];

  Future<void> _add() async {
    final TextEditingController name = TextEditingController();
    String color = _palette[0];
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) => AlertDialog(
          title: const Text('New subject'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Subject name'),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: _palette.map((String hex) {
                  final bool active = hex == color;
                  return GestureDetector(
                    onTap: () => setDialogState(() => color = hex),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _hex(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: active ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final String trimmed = name.text.trim();
    if (ok != true || trimmed.isEmpty) return;
    try {
      await ref.read(subjectRepositoryProvider).create(name: trimmed, color: color, icon: 'book');
      ref.invalidate(subjectsProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _delete(Subject subject) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('Delete ${subject.name}?'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(subjectRepositoryProvider).remove(subject.id);
      ref.invalidate(subjectsProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  static Color _hex(String value) {
    final String clean = value.replaceFirst('#', '');
    return Color(int.parse('FF$clean', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<Subject>> subjects = ref.watch(subjectsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subjects'),
        actions: <Widget>[
          IconButton(tooltip: 'Add subject', onPressed: _add, icon: const Icon(Icons.add)),
        ],
      ),
      body: SafeArea(
        child: subjects.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object e, StackTrace s) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('$e', style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            ),
          ),
          data: (List<Subject> rows) {
            if (rows.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('No subject yet', style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(
                        'Add the subjects you study. Then pick one on the timer screen.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(onPressed: _add, child: const Text('Add subject')),
                    ],
                  ),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (BuildContext context, int index) {
                final Subject s = rows[index];
                return ListTile(
                  leading: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(color: _hex(s.color), shape: BoxShape.circle),
                  ),
                  title: Text(s.name, style: theme.textTheme.titleLarge),
                  trailing: IconButton(
                    tooltip: 'Delete',
                    onPressed: () => _delete(s),
                    icon: const Icon(Icons.delete_outline),
                  ),
                );
              },
            );
          },
        ),
      ),
      floatingActionButton: subjects.maybeWhen(
        data: (List<Subject> rows) => rows.isEmpty
            ? null
            : FloatingActionButton(
                onPressed: _add,
                backgroundColor: theme.colorScheme.onSurface,
                foregroundColor: theme.colorScheme.surface,
                child: const Icon(Icons.add),
              ),
        orElse: () => null,
      ),
    );
  }
}
