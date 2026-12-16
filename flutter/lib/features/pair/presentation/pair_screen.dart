import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
                      ? 'Minimum reached. Chat is open.'
                      : '${DurationFormat.compact(lock.remainingSeconds)} left before chat opens.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 28),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final bool? ok = await showDialog<bool>(
                            context: context,
                            builder: (BuildContext context) => AlertDialog(
                              title: const Text('Change minimum'),
                              content: const Text('Both of you must agree. Your partner must accept the new value.'),
                              actions: <Widget>[
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                                TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Agree')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await ref.read(pairRepositoryProvider).proposeMinimum(lock.minMinutes);
                            _reload(ref);
                          }
                        },
                        child: Text('Minimum ${lock.minMinutes} min'),
                      ),
                    ),
                  ],
                ),
                if (pair.pendingMin != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'New minimum ${pair.pendingMin} min needs your agreement.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              await ref.read(pairRepositoryProvider).acceptMinimum();
                              _reload(ref);
                            },
                            child: const Text('Agree'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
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
