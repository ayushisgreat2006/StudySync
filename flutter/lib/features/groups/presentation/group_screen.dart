import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/utils/time_utils.dart';
import '../data/group_repository.dart';

class GroupScreen extends ConsumerStatefulWidget {
  const GroupScreen({super.key});

  @override
  ConsumerState<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends ConsumerState<GroupScreen> {
  String? _selectedId;

  Future<void> _joinOrCreate(bool create) async {
    final TextEditingController input = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(create ? 'New group' : 'Join a group'),
        content: TextField(
          controller: input,
          textCapitalization: create ? TextCapitalization.sentences : TextCapitalization.characters,
          decoration: InputDecoration(labelText: create ? 'Group name' : 'Invite code'),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(create ? 'Create' : 'Join')),
        ],
      ),
    );
    if (ok != true || input.text.trim().isEmpty) return;
    try {
      if (create) {
        final GroupSummary group = await ref.read(groupRepositoryProvider).create(input.text.trim());
        _selectedId = group.id;
      } else {
        await ref.read(groupRepositoryProvider).join(input.text.trim().toUpperCase());
      }
      ref.invalidate(myGroupsProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<List<GroupSummary>> groups = ref.watch(myGroupsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group'),
        actions: <Widget>[
          IconButton(onPressed: () => _joinOrCreate(false), icon: const Icon(Icons.login)),
          IconButton(onPressed: () => _joinOrCreate(true), icon: const Icon(Icons.add)),
        ],
      ),
      body: SafeArea(
        child: groups.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object e, StackTrace s) => Center(child: Text('$e', style: theme.textTheme.bodyMedium)),
          data: (List<GroupSummary> rows) {
            if (rows.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('Study with friends', style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(
                        'Create a group and share the invite code. Everyone sees today\'s time.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(onPressed: () => _joinOrCreate(true), child: const Text('Create a group')),
                      const SizedBox(height: 10),
                      OutlinedButton(onPressed: () => _joinOrCreate(false), child: const Text('Join with a code')),
                    ],
                  ),
                ),
              );
            }
            final GroupSummary selected = rows.firstWhere(
              (GroupSummary g) => g.id == _selectedId,
              orElse: () => rows.first,
            );
            return Column(
              children: <Widget>[
                SizedBox(
                  height: 52,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    scrollDirection: Axis.horizontal,
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final GroupSummary g = rows[index];
                      return ChoiceChip(
                        label: Text('${g.name} (${g.members})${g.owner ? ' · owner' : ''}'),
                        selected: g.id == selected.id,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _selectedId = g.id),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: <Widget>[
                      Text('INVITE CODE', style: theme.textTheme.labelSmall),
                      const Spacer(),
                      if (selected.inviteCode != null)
                        SelectableText(
                          selected.inviteCode!,
                          style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 3),
                        )
                      else
                        Text('owner only', style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
                Expanded(child: _GroupLeaderboard(groupId: selected.id)),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GroupLeaderboard extends ConsumerWidget {
  const _GroupLeaderboard({required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    // Live presence comes from the socket.
    ref.watch(socketServiceProvider).connection;
    final AsyncValue<GroupDetail> detail = ref.watch(groupDetailProvider(groupId));

    return detail.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object e, StackTrace s) => Center(child: Text('$e', style: theme.textTheme.bodyMedium)),
      data: (GroupDetail group) {
        final List<GroupMember> studying = group.members.where((GroupMember m) => m.studyingNow).toList();
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(groupDetailProvider(groupId)),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: <Widget>[
              Text('STUDYING NOW', style: theme.textTheme.labelSmall),
              const SizedBox(height: 8),
              if (studying.isEmpty)
                Text('Nobody is studying right now.', style: theme.textTheme.bodyMedium)
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: studying
                      .map((GroupMember m) => Chip(
                            avatar: const Icon(Icons.circle, size: 8),
                            label: Text(m.displayName),
                          ))
                      .toList(),
                ),
              const SizedBox(height: 24),
              Text('TODAY', style: theme.textTheme.labelSmall),
              const SizedBox(height: 8),
              ...group.members.asMap().entries.map((MapEntry<int, GroupMember> entry) {
                final int rank = entry.key + 1;
                final GroupMember m = entry.value;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 32,
                        child: Text('$rank', style: theme.textTheme.titleLarge),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(m.displayName, style: theme.textTheme.titleLarge),
                            if (m.studyingNow)
                              Text('studying now', style: theme.textTheme.labelSmall),
                          ],
                        ),
                      ),
                      Text(DurationFormat.compact(m.todaySeconds), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                );
              }),
              const Divider(height: 32),
              Text('WEEK TOTAL', style: theme.textTheme.labelSmall),
              const SizedBox(height: 8),
              ...group.members.map(
                (GroupMember m) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: <Widget>[
                      Expanded(child: Text(m.displayName, style: theme.textTheme.bodyLarge)),
                      Text(DurationFormat.compact(m.weekSeconds), style: theme.textTheme.bodyLarge),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
