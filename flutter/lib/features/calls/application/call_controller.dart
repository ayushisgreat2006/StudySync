import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CallPhase { idle, incoming, outgoing, connected, ended }

class CallState {
  const CallState({
    this.phase = CallPhase.idle,
    this.callerName = 'Study partner',
    this.video = false,
    this.startedAt,
    this.callId,
  });

  final CallPhase phase;
  final String callerName;
  final bool video;
  final DateTime? startedAt;
  final String? callId;

  CallState copyWith({
    CallPhase? phase,
    String? callerName,
    bool? video,
    DateTime? startedAt,
    String? callId,
    bool clearStartedAt = false,
  }) {
    return CallState(
      phase: phase ?? this.phase,
      callerName: callerName ?? this.callerName,
      video: video ?? this.video,
      startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      callId: callId ?? this.callId,
    );
  }
}

class CallController extends StateNotifier<CallState> {
  CallController() : super(const CallState());

  Timer? _ticker;
  final StreamController<int> _elapsed = StreamController<int>.broadcast();
  Stream<int> get elapsedSeconds => _elapsed.stream;

  void simulateIncoming({String callerName = 'Study partner', bool video = false}) {
    state = CallState(phase: CallPhase.incoming, callerName: callerName, video: video, callId: 'demo');
  }

  void startOutgoing({String calleeName = 'Study partner', bool video = false}) {
    state = CallState(phase: CallPhase.outgoing, callerName: calleeName, video: video, callId: 'demo');
  }

  void accept() {
    state = state.copyWith(phase: CallPhase.connected, startedAt: DateTime.now());
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.startedAt != null) {
        _elapsed.add(DateTime.now().difference(state.startedAt!).inSeconds);
      }
    });
  }

  void dismiss() {
    _ticker?.cancel();
    state = const CallState(phase: CallPhase.idle);
  }

  void end() {
    _ticker?.cancel();
    state = const CallState(phase: CallPhase.ended);
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (state.phase == CallPhase.ended) state = const CallState();
    });
  }

  void cancel() => dismiss();

  @override
  void dispose() {
    _ticker?.cancel();
    _elapsed.close();
    super.dispose();
  }
}

final StateNotifierProvider<CallController, CallState> callControllerProvider =
    StateNotifierProvider<CallController, CallState>((Ref ref) => CallController());
