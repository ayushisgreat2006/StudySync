import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../data/timer_repository.dart';
import '../domain/timer_math.dart';

class TimerUiState {
  const TimerUiState({
    this.snapshot,
    this.loading = true,
    this.error,
    this.queued = 0,
    this.tick = 0,
    this.mode = TimerMode.stopwatch,
    this.targetMinutes = 0,
    this.subjectId,
  });

  final TimerSnapshot? snapshot;
  final bool loading;
  final String? error;
  final int queued;
  final int tick;
  final TimerMode mode;
  final int targetMinutes;
  final String? subjectId;

  bool get hasTimer => snapshot != null;

  TimerUiState copyWith({
    TimerSnapshot? snapshot,
    bool? loading,
    String? error,
    int? queued,
    int? tick,
    TimerMode? mode,
    int? targetMinutes,
    String? subjectId,
    bool clearTimer = false,
    bool clearError = false,
  }) {
    return TimerUiState(
      snapshot: clearTimer ? null : (snapshot ?? this.snapshot),
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      queued: queued ?? this.queued,
      tick: tick ?? this.tick,
      mode: mode ?? this.mode,
      targetMinutes: targetMinutes ?? this.targetMinutes,
      subjectId: clearTimer ? null : (subjectId ?? this.subjectId),
    );
  }
}

final StateNotifierProvider<TimerController, TimerUiState>
    timerControllerProvider =
    StateNotifierProvider<TimerController, TimerUiState>((Ref ref) {
  final TimerController controller = TimerController(
    ref.watch(timerRepositoryProvider),
    ref,
  );
  controller.init();
  return controller;
});

class TimerController extends StateNotifier<TimerUiState> {
  TimerController(this._repo, this._ref) : super(const TimerUiState());

  final TimerRepository _repo;
  final Ref _ref;
  Timer? _ticker;
  StreamSubscription<Map<String, dynamic>>? _socketSub;

  Future<void> init() async {
    await _refresh();
    if (!mounted) return;
    _socketSub = _ref
        .read(socketServiceProvider)
        .events
        .listen((Map<String, dynamic> message) {
      final String event = message['event'] as String? ?? '';
      if (!event.startsWith('timer:')) return;
      final data = message['data'] as Map;
      if (!data.containsKey('timer')) return;
      final raw = data['timer'];
      final next =
          raw is Map && raw['active'] != false && event != 'timer:stopped'
              ? _repo.parseTimer(Map<String, dynamic>.from(raw))
              : null;
      state = state.copyWith(
          snapshot: next,
          clearTimer: next == null,
          loading: false,
          clearError: true);
    });
    _startTicker();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final TimerSnapshot? s = state.snapshot;
      if (s != null && s.isRunning) {
        state = state.copyWith(tick: state.tick + 1);
        if (s.mode == TimerMode.countdown) {
          final int remaining = remainingMs(
            elapsed: s.elapsedMsAt(DateTime.now().millisecondsSinceEpoch),
            targetMs: s.targetMs(),
          );
          if (remaining <= 0) {
            stop();
          }
        }
      }
    });
  }

  Future<void> _refresh() async {
    try {
      final (TimerSnapshot?, int) result = await _repo.active();
      final int queued = await _repo.queueLength();
      if (!mounted) return;
      state = state.copyWith(
        snapshot: result.$1,
        loading: false,
        queued: queued,
        clearTimer: result.$1 == null,
        clearError: true,
      );
      if (result.$1 == null && queued > 0) {
        await _repo.flushQueue();
      }
    } on ApiException catch (e) {
      if (mounted) state = state.copyWith(loading: false, error: e.message);
    }
  }

  Future<void> refresh() => _refresh();

  /// Picks the subject for the next timer run. Ignored while a timer exists.
  void selectSubject(String? subjectId) {
    if (state.snapshot != null) return;
    state = state.copyWith(subjectId: subjectId, clearError: true);
  }

  Future<void> start(
      {String? subjectId, TimerMode? mode, int? targetMinutes}) async {
    final TimerMode useMode = mode ?? state.mode;
    final int target = targetMinutes ?? state.targetMinutes;
    final String? useSubject = subjectId ?? state.subjectId;
    state = state.copyWith(
        mode: useMode,
        targetMinutes: target,
        subjectId: useSubject,
        clearError: true);
    try {
      final TimerSnapshot? snapshot = await _repo.start(
        mode: useMode,
        subjectId: useSubject,
        targetMinutes: target,
      );
      state = state.copyWith(snapshot: snapshot, loading: false);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
    }
  }

  Future<void> togglePause() async {
    final TimerSnapshot? snapshot = state.snapshot;
    if (snapshot == null) return;
    try {
      final TimerSnapshot? next =
          snapshot.isRunning ? await _repo.pause() : await _repo.resume();
      state = state.copyWith(snapshot: next);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
    }
  }

  bool _stopping = false;
  Future<void> stop() async {
    if (_stopping) return;
    _stopping = true;
    try {
      await _repo.stop();
      state = state.copyWith(clearTimer: true);
    } on ApiException catch (e) {
      state = state.copyWith(error: e.message);
    } finally {
      _stopping = false;
    }
  }

  void setMode(TimerMode mode, {int targetMinutes = 0}) {
    state = state.copyWith(mode: mode, targetMinutes: targetMinutes);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _socketSub?.cancel();
    super.dispose();
  }
}
