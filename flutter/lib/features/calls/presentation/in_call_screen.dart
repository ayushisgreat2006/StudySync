import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/call_controller.dart';

class CallOverlay extends ConsumerWidget {
  const CallOverlay({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = ref.watch(callControllerProvider);
    final visible = call.phase != CallPhase.idle;
    final incoming = call.phase == CallPhase.incoming;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = switch (call.phase) {
      CallPhase.incoming => 'Study alarm',
      CallPhase.outgoing => call.sending ? 'Sending alarm…' : 'Alarm sent',
      CallPhase.ended => call.reason,
      CallPhase.idle => '',
    };
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(
          excluding: visible,
          child: ExcludeSemantics(excluding: visible, child: child)),
      if (visible)
        Material(
            color: colors.surface,
            child: SafeArea(
                child: Center(
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(children: [
                          Icon(Icons.alarm_rounded,
                              color: colors.primary, size: 32),
                          const SizedBox(height: 10),
                          Text(status, semanticsLabel: status),
                          const SizedBox(height: 44),
                          _Ring(
                              active: call.phase == CallPhase.incoming &&
                                  !MediaQuery.disableAnimationsOf(context),
                              child: CircleAvatar(
                                  radius: 55,
                                  backgroundColor:
                                      colors.surfaceContainerHighest,
                                  child: Text(
                                      call.name.isEmpty
                                          ? '?'
                                          : call.name.characters.first
                                              .toUpperCase(),
                                      style: theme.textTheme.displayMedium))),
                          const SizedBox(height: 20),
                          Text(call.name,
                              style: theme.textTheme.headlineMedium,
                              textAlign: TextAlign.center),
                          const SizedBox(height: 54),
                          if (call.active)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: incoming
                                    ? colors.primary
                                    : colors.surfaceContainerHighest,
                                foregroundColor: incoming
                                    ? colors.onPrimary
                                    : colors.onSurface,
                              ),
                              icon: Icon(incoming
                                  ? Icons.alarm_off_rounded
                                  : Icons.close_rounded),
                              label:
                                  Text(incoming ? 'Dismiss' : 'Cancel alarm'),
                              onPressed: () => call.finish(),
                            ),
                        ]))))),
    ]);
  }
}

class _Ring extends StatefulWidget {
  const _Ring({required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  State<_Ring> createState() => _RingState();
}

class _RingState extends State<_Ring> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1050));
  @override
  void initState() {
    super.initState();
    if (widget.active) pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_Ring oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      if (widget.active) {
        pulse.repeat(reverse: true);
      } else {
        pulse.reset();
      }
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    final tint = Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
        child: AnimatedBuilder(
            animation: pulse,
            child: widget.child,
            builder: (_, child) {
              final t = Curves.easeInOut.transform(pulse.value);
              return DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                    BoxShadow(
                        color: tint.withValues(alpha: .16),
                        spreadRadius: 7 + 9 * t),
                    BoxShadow(
                        color: tint.withValues(alpha: .10),
                        spreadRadius: 16 + 15 * t),
                    BoxShadow(
                        color: tint.withValues(alpha: .30 * t),
                        blurRadius: 22,
                        spreadRadius: 10)
                  ]),
                  child: child);
            }));
  }
}
