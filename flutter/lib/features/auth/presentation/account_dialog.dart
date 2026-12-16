import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../pair/data/pair_repository.dart';
import '../../stats/data/stats_repository.dart';
import '../application/auth_controller.dart';

Future<void> editAccount(BuildContext context, WidgetRef ref,
    {bool goal = false, int? minutes}) async {
  final user = ref.read(authControllerProvider).user;
  if (user == null) return;
  final initial = minutes ?? user.dailyGoalMinutes;
  String name = user.displayName,
      email = user.email,
      hours = '${initial ~/ 60}',
      mins = '${initial % 60}';
  bool busy = false;
  String? error;
  await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
            Future<void> save() async {
              final h = int.tryParse(hours), m = int.tryParse(mins);
              final total = (h ?? 0) * 60 + (m ?? 0);
              if (goal &&
                  (h == null ||
                      m == null ||
                      h < 0 ||
                      m < 0 ||
                      m > 59 ||
                      total < 10 ||
                      total > 1440)) {
                update(() => error = 'Choose 10 minutes to 24 hours.');
                return;
              }
              if (!goal &&
                  (name.isEmpty ||
                      !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email))) {
                update(() => error = 'Enter your name and a valid email.');
                return;
              }
              update(() {
                busy = true;
                error = null;
              });
              try {
                await ref.read(authControllerProvider.notifier).updateProfile(
                    goal
                        ? {'dailyGoalMinutes': total}
                        : {'displayName': name, 'email': email});
                if (!context.mounted) return;
                ref.invalidate(pairStateProvider);
                if (goal) ref.invalidate(statsSummaryProvider);
                if (ctx.mounted) Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content:
                        Text(goal ? 'Daily goal saved' : 'Profile saved')));
              } on ApiException catch (e) {
                if (ctx.mounted) {
                  update(() {
                    busy = false;
                    error = e.message;
                  });
                }
              }
            }

            return AlertDialog(
                scrollable: true,
                title: Text(goal ? 'Daily study goal' : 'Edit profile'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (goal) ...[
                    const Text(
                        'This changes only your goal and your chat minimum.'),
                    Row(children: [
                      Expanded(
                          child: TextFormField(
                              initialValue: hours,
                              enabled: !busy,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Hours'),
                              onChanged: (s) => hours = s.trim())),
                      const SizedBox(width: 12),
                      Expanded(
                          child: TextFormField(
                              initialValue: mins,
                              enabled: !busy,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'Minutes'),
                              onChanged: (s) => mins = s.trim())),
                    ]),
                  ] else ...[
                    TextFormField(
                        initialValue: name,
                        enabled: !busy,
                        maxLength: 40,
                        decoration:
                            const InputDecoration(labelText: 'Display name'),
                        onChanged: (s) => name = s.trim()),
                    TextFormField(
                        initialValue: email,
                        enabled: !busy,
                        maxLength: 160,
                        keyboardType: TextInputType.emailAddress,
                        decoration:
                            const InputDecoration(labelText: 'Sign-in email'),
                        onChanged: (s) => email = s.trim()),
                  ],
                  if (error != null)
                    Text(error!,
                        style:
                            TextStyle(color: Theme.of(ctx).colorScheme.error))
                ]),
                actions: [
                  TextButton(
                      onPressed: busy ? null : () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: busy ? null : save,
                      child: Text(busy ? 'Saving…' : 'Save')),
                ]);
          }));
}
