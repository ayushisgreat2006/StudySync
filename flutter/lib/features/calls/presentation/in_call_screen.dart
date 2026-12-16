import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/time_utils.dart';
import '../application/call_controller.dart';

class CallOverlay extends ConsumerWidget {
  const CallOverlay({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final call = ref.watch(callControllerProvider);
    final visible = call.phase != CallPhase.idle;
    final connected = call.phase == CallPhase.connected;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = switch (call.phase) {
      CallPhase.incoming => 'Incoming voice call',
      CallPhase.outgoing => 'Calling…',
      CallPhase.connecting => 'Connecting…',
      CallPhase.connected => call.reason.isEmpty ? 'Voice call' : call.reason,
      CallPhase.ended => call.reason,
      CallPhase.idle => '',
    };
    Widget action(IconData icon, String text, VoidCallback tap,
            {Color? color, bool selected = false}) =>
        Column(mainAxisSize: MainAxisSize.min, children: [
          IconButton.filled(
              style: IconButton.styleFrom(
                  minimumSize: const Size.square(60),
                  backgroundColor: color ??
                      (selected
                          ? colors.primary
                          : colors.surfaceContainerHighest),
                  foregroundColor: color != null
                      ? Colors.white
                      : selected
                          ? colors.onPrimary
                          : colors.onSurface),
              onPressed: tap,
              icon: Icon(icon, size: 27, semanticLabel: text)),
          const SizedBox(height: 8),
          Text(text, style: theme.textTheme.bodySmall)
        ]);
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
                          Icon(Icons.graphic_eq_rounded,
                              color: colors.primary, size: 32),
                          const SizedBox(height: 10),
                          Text(status, semanticsLabel: status),
                          const SizedBox(height: 44),
                          CircleAvatar(
                              radius: 55,
                              backgroundColor: colors.surfaceContainerHighest,
                              child: Text(
                                  call.name.isEmpty
                                      ? '?'
                                      : call.name.characters.first
                                          .toUpperCase(),
                                  style: theme.textTheme.displayMedium)),
                          const SizedBox(height: 20),
                          Text(call.name,
                              style: theme.textTheme.headlineMedium,
                              textAlign: TextAlign.center),
                          if (connected)
                            StreamBuilder<int>(
                                stream: Stream.periodic(
                                    const Duration(seconds: 1), (n) => n),
                                builder: (context, _) => Text(
                                    DurationFormat.clock(DateTime.now()
                                        .difference(call.since!)
                                        .inMilliseconds),
                                    style: TextStyle(
                                        color: colors.primary,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ]))),
                          const SizedBox(height: 70),
                          Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 23,
                              runSpacing: 12,
                              children: [
                                if (connected)
                                  action(
                                      call.muted ? Icons.mic_off : Icons.mic,
                                      call.muted ? 'Unmute' : 'Mute',
                                      call.toggleMute,
                                      selected: call.muted),
                                if (call.active)
                                  action(
                                      Icons.call_end,
                                      call.phase == CallPhase.incoming
                                          ? 'Decline'
                                          : 'End',
                                      () => call.finish(),
                                      color: const Color(0xffc33742)),
                                if (call.phase == CallPhase.incoming)
                                  action(Icons.call, 'Answer', call.accept,
                                      color: const Color(0xff00845e)),
                                if (connected)
                                  action(
                                      call.speaker
                                          ? Icons.volume_up
                                          : Icons.hearing,
                                      'Speaker',
                                      call.toggleSpeaker,
                                      selected: call.speaker),
                              ])
                        ]))))),
    ]);
  }
}
