import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AlarmCallScreen extends StatefulWidget {
  const AlarmCallScreen({super.key});

  @override
  State<AlarmCallScreen> createState() => _AlarmCallScreenState();
}

class _AlarmCallScreenState extends State<AlarmCallScreen> {
  static const MethodChannel _alarmChannel = MethodChannel('studysync/alarm');
  Timer? _clock;
  String _time = '';
  String _name = 'Study alarm';

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _updateTime();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _updateTime());
    _startAlarm();
  }

  void _updateTime() {
    final now = DateTime.now();
    setState(() {
      _time =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _startAlarm() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _name = prefs.getString('alarm_name') ?? 'Study alarm');
    final String? uri = prefs.getString('alarm_tone_uri');
    await _alarmChannel
        .invokeMethod('play', <String, dynamic>{'uri': uri}).catchError((_) {});
  }

  Future<void> _stopAlarm() async {
    await _alarmChannel.invokeMethod('stop').catchError((_) {});
  }

  Future<void> _dismiss() async {
    await _stopAlarm();
    if (mounted) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      context.go('/');
    }
  }

  Future<void> _snooze() async {
    await _stopAlarm();
    if (mounted) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Snoozed for 5 minutes')),
      );
      context.go('/');
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _alarmChannel.invokeMethod('stop').catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
          child: Column(
            children: <Widget>[
              const SizedBox(height: 40),
              Text(
                _time,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 96,
                  fontWeight: FontWeight.w200,
                  letterSpacing: -2,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.secondary,
                    fontSize: 28),
              ),
              const Spacer(),
              _SwipeAction(
                label: 'Swipe to snooze',
                color: Colors.orangeAccent,
                onTriggered: _snooze,
              ),
              const SizedBox(height: 24),
              _SwipeAction(
                label: 'Swipe to dismiss',
                color: Colors.redAccent,
                onTriggered: _dismiss,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwipeAction extends StatefulWidget {
  const _SwipeAction({
    required this.label,
    required this.color,
    required this.onTriggered,
  });

  final String label;
  final Color color;
  final VoidCallback onTriggered;

  @override
  State<_SwipeAction> createState() => _SwipeActionState();
}

class _SwipeActionState extends State<_SwipeAction> {
  double _drag = 0;
  double _maxDrag = 0;

  void _animateBack() {
    setState(() => _drag = 0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        _maxDrag = c.maxWidth - 72;
        return Container(
          height: 72,
          decoration: BoxDecoration(
            color: widget.color.withOpacity(0.15),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: widget.color.withOpacity(0.4)),
          ),
          child: Stack(
            children: <Widget>[
              Center(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    color: widget.color,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Positioned(
                left: _drag,
                top: 4,
                child: GestureDetector(
                  onHorizontalDragUpdate: (DragUpdateDetails d) {
                    setState(() {
                      _drag = (_drag + d.delta.dx).clamp(0.0, _maxDrag);
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    if (_drag > _maxDrag * 0.75) {
                      widget.onTriggered();
                    } else {
                      _animateBack();
                    }
                  },
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.chevron_right,
                        color: Colors.white, size: 32),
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
