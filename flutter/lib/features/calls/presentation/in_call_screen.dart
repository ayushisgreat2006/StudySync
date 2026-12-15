import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/time_utils.dart';
import '../application/call_controller.dart';

class InCallScreen extends ConsumerStatefulWidget {
  const InCallScreen({super.key});

  @override
  ConsumerState<InCallScreen> createState() => _InCallScreenState();
}

class _InCallScreenState extends ConsumerState<InCallScreen> {
  int _elapsed = 0;
  bool _muted = false;
  bool _speaker = false;

  @override
  void initState() {
    super.initState();
    ref.read(callControllerProvider.notifier).elapsedSeconds.listen((int v) {
      if (mounted) setState(() => _elapsed = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final CallState state = ref.watch(callControllerProvider);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: <Widget>[
              const SizedBox(height: 40),
              Text(
                state.callerName,
                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                DurationFormat.clock(_elapsed * 1000),
                style: const TextStyle(color: Colors.white70, fontSize: 48, fontWeight: FontWeight.w300),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  _circleButton(
                    icon: _muted ? Icons.mic_off : Icons.mic,
                    label: 'Mute',
                    onTap: () => setState(() => _muted = !_muted),
                  ),
                  _circleButton(
                    icon: _speaker ? Icons.volume_up : Icons.volume_down,
                    label: 'Speaker',
                    onTap: () => setState(() => _speaker = !_speaker),
                  ),
                  _circleButton(
                    icon: Icons.call_end,
                    label: 'End',
                    color: Colors.red,
                    onTap: () {
                      ref.read(callControllerProvider.notifier).end();
                      if (context.mounted) context.go('/');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _circleButton({required IconData icon, required String label, required VoidCallback onTap, Color color = Colors.white24}) {
    return Column(
      children: <Widget>[
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(36),
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }
}
