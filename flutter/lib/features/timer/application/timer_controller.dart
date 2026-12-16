import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../stats/data/stats_repository.dart';
import '../../pair/data/pair_repository.dart';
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
    final restored = await _repo.restore();
    if (!mounted) return;
    _pending.addAll(restored.$2);
    _finished.addAll(_pending.keys);
    state = state.copyWith(
        snapshot: restored.$1,
        queued: _pending.length,
        loading: restored.$1 == null && _pending.isEmpty);
    unawaited(_drain());
    if (!mounted) return;
    _socketSub = _ref
        .read(socketServiceProvider)
        .events
        .listen((Map<String, dynamic> message) {
      final String event = message['event'] as String? ?? '';
      if (event == 'timer:sync') unawaited(_drain());
      if (_local || _pending.isNotEmpty) return;
      if (!event.startsWith('timer:')) return;
      final data = message['data'] as Map;
      if (!data.containsKey('timer')) return;
      final raw = data['timer'];
      if (raw is Map &&
          (_finished.contains(raw['id']) ||
              (event == 'timer:stopped' && raw['id'] != state.snapshot?.id))) {
        return;
      }
      _revision++;
      final next =
          raw is Map && raw['active'] != false && event != 'timer:stopped'
              ? _repo.parseTimer(Map<String, dynamic>.from(raw))
              : null;
      _cache(next);
      state = state.copyWith(
          snapshot: next,
          clearTimer: next == null,
          loading: false,
          clearError: true);
    });
    _startTicker();
    if (!_local && _pending.isEmpty) await _refresh();
  }

  void _cache(TimerSnapshot? timer) {
    unawaited(_repo.cacheActive(timer).catchError((Object _) {}));
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final TimerSnapshot? s = state.snapshot;
      if (s != null && s.isRunning) {
        state = state.copyWith(tick: state.tick + 1);
        if (s.mode == TimerMode.countdown) {
          final int remaining = remainingMs(
            elapsed: s.elapsedMsAt(_now),
            targetMs: s.targetMs(),
          );
          if (remaining <= 0) {
            stop();
          }
        }
      }
    });
  }

  int get _now => _ref.read(socketServiceProvider).clock.nowMs;
  bool get _local => state.snapshot?.id.startsWith('local-') ?? false;
  final _pending = <String, int>{};
  final _finished = <String>{};
  int _revision = 0;
  Timer? _retry;
  bool _sending = false;
  int _delay = 2;

  Future<void> _drain() async {
    if (_sending || _pending.isEmpty) return;
    _sending = true;
    _retry?.cancel();
    try {
      while (mounted && _pending.isNotEmpty) {
        final id = _pending.keys.first;
        await _repo.syncStop(id, _pending[id]!);
        if (!mounted) return;
        _pending.remove(id);
        _delay = 2;
        state = state.copyWith(queued: _pending.length, clearError: true);
        _ref.invalidate(statsSummaryProvider);
        _ref.invalidate(heatmapProvider);
        _ref.invalidate(pairStateProvider);
      }
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.statusCode >= 400 && e.statusCode < 500) {
        state = state.copyWith(error: e.message);
      }
      _retry = Timer(Duration(seconds: _delay), _drain);
      if (_delay < 60) _delay *= 2;
    } finally {
      _sending = false;
    }
  }

  Future<void> _refresh() async {
    if (_local || _pending.isNotEmpty) return;
    final rev = _revision;
    try {
      final result = await _repo.active();
      if (!mounted || rev != _revision || _finished.contains(result.$1?.id)) {
        return;
      }
      _cache(result.$1);
      state = state.copyWith(
          snapshot: result.$1,
          loading: false,
          clearTimer: result.$1 == null,
          clearError: true);
    } on ApiException catch (e) {
      if (mounted && rev == _revision) {
        state = state.copyWith(loading: false, error: e.message);
      }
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
    if (state.hasTimer) return;
    _revision++;
    final TimerMode useMode = mode ?? state.mode;
    final int target = targetMinutes ?? state.targetMinutes;
    final String? useSubject = subjectId ?? state.subjectId;
    state = state.copyWith(
        mode: useMode,
        targetMinutes: target,
        subjectId: useSubject,
        clearError: true);
    try {
      if (_pending.isNotEmpty ||
          !_ref.read(socketServiceProvider).isConnected) {
        final timer = TimerSnapshot(
            id: 'local-${DateTime.now().microsecondsSinceEpoch}',
            status: TimerStatus.running,
            mode: useMode,
            startedAtMs: _now,
            accumulatedMs: 0,
            targetMinutes: target,
            subjectId: useSubject);
        await _repo.save(timer);
        if (mounted) state = state.copyWith(snapshot: timer, loading: false);
        return;
      }
      final TimerSnapshot? snapshot = await _repo.start(
        mode: useMode,
        subjectId: useSubject,
        targetMinutes: target,
      );
      if (mounted && !_finished.contains(snapshot?.id)) {
        _cache(snapshot);
        state = state.copyWith(snapshot: snapshot, loading: false);
      }
    } on ApiException catch (e) {
      if (mounted) state = state.copyWith(error: e.message);
    } catch (_) {
      if (mounted) {
        state = state.copyWith(error: 'Could not save locally. Try again.');
      }
    }
  }

  Future<void> togglePause() async {
    final TimerSnapshot? snapshot = state.snapshot;
    if (snapshot == null) return;
    try {
      if (_local) {
        final now = _now;
        final next = TimerSnapshot(
            id: snapshot.id,
            status:
                snapshot.isRunning ? TimerStatus.paused : TimerStatus.running,
            mode: snapshot.mode,
            startedAtMs: snapshot.isRunning ? null : now,
            pausedAtMs: snapshot.isRunning ? now : null,
            accumulatedMs: snapshot.elapsedMsAt(now),
            targetMinutes: snapshot.targetMinutes,
            subjectId: snapshot.subjectId);
        await _repo.save(next);
        if (mounted && !_finished.contains(next.id)) {
          state = state.copyWith(snapshot: next);
        }
        return;
      }
      final TimerSnapshot? next =
          snapshot.isRunning ? await _repo.pause() : await _repo.resume();
      if (mounted && !_finished.contains(snapshot.id)) {
        _cache(next);
        state = state.copyWith(snapshot: next);
      }
    } on ApiException catch (e) {
      if (mounted) state = state.copyWith(error: e.message);
    } catch (_) {
      if (mounted) {
        state = state.copyWith(error: 'Could not save locally. Try again.');
      }
    }
  }

  Future<void> stop() async {
    final timer = state.snapshot;
    if (timer == null) return;
    final end = _now;
    _revision++;
    _finished.add(timer.id);
    state = state.copyWith(clearTimer: true, clearError: true, loading: false);
    try {
      await _repo.save(timer, stoppedAt: end);
    } catch (_) {
      _finished.remove(timer.id);
      if (mounted) {
        state = state.copyWith(
            snapshot: timer,
            error: 'Could not save locally. Please retry Stop.');
      }
      return;
    }
    if (!mounted) return;
    _pending[timer.id] = end;
    state = state.copyWith(queued: _pending.length);
    unawaited(_drain());
  }

  void setMode(TimerMode mode, {int targetMinutes = 0}) {
    state = state.copyWith(mode: mode, targetMinutes: targetMinutes);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _socketSub?.cancel();
    _retry?.cancel();
    super.dispose();
  }
}
