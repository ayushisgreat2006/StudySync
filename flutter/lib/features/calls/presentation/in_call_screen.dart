import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
                          const SizedBox(height: 10),
                          if (!incoming) Text(status, semanticsLabel: status),
                          if (call.active) const _AlarmLabel(),
                          const SizedBox(height: 44),
                          _Ring(
                              active: call.phase == CallPhase.incoming &&
                                  !MediaQuery.disableAnimationsOf(context),
                              child: CircleAvatar(
                                  radius: 55,
                                  backgroundColor:
                                      colors.surfaceContainerHighest,
                                  child: const Icon(Icons.alarm_rounded,
                                      size: 54))),
                          const SizedBox(height: 26),
                          const _AlarmClock(),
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

class _AlarmClock extends StatefulWidget {
  const _AlarmClock();
  @override
  State<_AlarmClock> createState() => _AlarmClockState();
}

class _AlarmClockState extends State<_AlarmClock> {
  Timer? _tick;
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _tick = Timer(
        Duration(milliseconds: 60000 - now.second * 1000 - now.millisecond),
        () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(TimeOfDay.now().format(context),
          style: Theme.of(context)
              .textTheme
              .displayLarge
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])));
}

class _AlarmLabel extends StatefulWidget {
  const _AlarmLabel();
  @override
  State<_AlarmLabel> createState() => _AlarmLabelState();
}

class _AlarmLabelState extends State<_AlarmLabel> {
  final prefs = SharedPreferences.getInstance();
  @override
  Widget build(BuildContext context) => FutureBuilder<SharedPreferences>(
      future: prefs,
      builder: (_, snapshot) => Text(
          snapshot.data?.getString('alarm_name') ?? 'Study alarm',
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis));
}
