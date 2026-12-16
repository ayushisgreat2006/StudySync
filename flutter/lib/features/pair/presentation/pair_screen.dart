import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/presentation/account_dialog.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_utils.dart';
import '../../auth/application/auth_controller.dart';
import '../../../core/config/app_config.dart';
import '../../calls/application/call_controller.dart';
import '../data/pair_repository.dart';

class PairScreen extends ConsumerWidget {
  const PairScreen({super.key});

  void _reload(WidgetRef ref) {
    ref.invalidate(pairStateProvider);
  }

  Future<void> _requestDialog(BuildContext context, WidgetRef ref) async {
    final TextEditingController input = TextEditingController();
    double minutes = 180;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) => AlertDialog(
          title: const Text('Pair with a friend'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(controller: input, decoration: const InputDecoration(labelText: 'Username')),
              const SizedBox(height: 16),
              Text('Daily minimum: ${minutes.round()} min'),
              Slider(
                value: minutes,
                min: 30,
                max: 480,
                divisions: 15,
                onChanged: (double v) => setState(() => minutes = v),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send')),
          ],
        ),
      ),
    );
    if (ok != true || input.text.trim().isEmpty) return;
    try {
      await ref.read(pairRepositoryProvider).request(username: input.text.trim(), minMinutes: minutes.round());
      _reload(ref);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final AsyncValue<PairState> state = ref.watch(pairStateProvider);
    final String displayName = ref.watch(authControllerProvider).user?.displayName ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pair'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Devices',
            icon: const Icon(Icons.phone_android),
            onPressed: () => context.push('/devices'),
          ),
        ],
      ),
      body: SafeArea(
        child: state.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object e, StackTrace s) => Center(child: Text('$e', style: theme.textTheme.bodyMedium)),
          data: (PairState pair) {
            if (!pair.paired) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: <Widget>[
                  Text('Hi $displayName', style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    'Pair with one person. You both choose a daily minimum. Your streak grows only when both of you reach it.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 28),
                  if (pair.pendingRequest != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              pair.pendingRequest!.incoming
                                  ? '${pair.pendingRequest!.partner?.displayName ?? 'Someone'} wants to pair'
                                  : 'Waiting for ${pair.pendingRequest!.partner?.displayName ?? 'your friend'}',
                              style: theme.textTheme.titleLarge,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Minimum ${pair.pendingRequest!.proposedMinutes} min per day',
                              style: theme.textTheme.bodyMedium,
                            ),
                            if (pair.pendingRequest!.incoming) ...<Widget>[
                              const SizedBox(height: 14),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () async {
                                        await ref.read(pairRepositoryProvider).accept(pair.pendingRequest!.pairId);
                                        _reload(ref);
                                      },
                                      child: const Text('Accept'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () async {
                                        await ref.read(pairRepositoryProvider).decline(pair.pendingRequest!.pairId);
                                        _reload(ref);
                                      },
                                      child: const Text('Decline'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    FilledButton(
                      onPressed: () => _requestDialog(context, ref),
                      child: const Text('Find a study partner'),
                    ),
                ],
              );
            }

            final ChatLock lock = pair.lock;
            final int streak = pair.streak;
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text('🔥', style: TextStyle(fontSize: 44, color: theme.colorScheme.onSurface)),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('$streak', style: theme.textTheme.displayMedium),
                        Text('DAY STREAK', style: theme.textTheme.labelSmall),
                      ],
                    ),
                    const SizedBox(width:12),
                    Expanded(child:Text(pair.partner?.displayName ?? '', maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.end,style: theme.textTheme.titleLarge)),
                    if(AppConfig.enableCalls && pair.partner!=null)
                      IconButton(tooltip:'Send alarm',icon:const Icon(Icons.alarm_add_rounded),
                        onPressed:()=>ref.read(callControllerProvider).start(pair.partner!.displayName)),
                  ],
                ),
                const SizedBox(height: 28),
                Text("TODAY'S MINIMUM", style: theme.textTheme.labelSmall),
                const SizedBox(height: 8),
                Text(
                  '${DurationFormat.compact(lock.todaySeconds)} / ${lock.minMinutes} min',
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: lock.progress,
                    minHeight: 10,
                    backgroundColor: theme.dividerColor,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  lock.unlocked
                      ? 'Chat is open today.'
                      : '${DurationFormat.compact(lock.remainingSeconds)} left before chat opens.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 28),
                OutlinedButton.icon(
                  onPressed: () => editAccount(context, ref, goal: true, minutes: lock.minMinutes),
                  icon: const Icon(Icons.flag_outlined),
                  label: Text('Edit my goal · ${lock.minMinutes} min'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Unlock partner chat today'),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text('Unlock chat for ${pair.partner?.displayName ?? "your partner"}?'),
                        content: const Text('They can chat until their local midnight. Study time and streaks stay unchanged.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unlock')),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await ref.read(pairRepositoryProvider).unlockPartner();
                      if (context.mounted) messenger.showSnackBar(const SnackBar(content: Text('Partner chat unlocked for today')));
                    } on ApiException catch (e) {
                      if (context.mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
                    }
                  },
                ),
                const SizedBox(height: 24),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await ref.read(pairRepositoryProvider).useFreeze();
                          _reload(ref);
                        },
                        icon: const Icon(Icons.ac_unit, size: 18),
                        label: Text('Freeze (${pair.freezeBudget - pair.freezesUsed} left)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                TextButton(
                  onPressed: () async {
                    await ref.read(pairRepositoryProvider).endPair();
                    _reload(ref);
                  },
                  child: Text('End pair', style: TextStyle(color: theme.colorScheme.secondary)),
                ),
                const SizedBox(height: 16),
                Text(
                  'Chat stays hidden. Open the timer screen and tap the lock in the top bar.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Icon(Icons.lock_outline, color: AppColors.secondaryDark),
              ],
            );
          },
        ),
      ),
    );
  }
}
