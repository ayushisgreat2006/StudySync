/**
 * Pure timer math. No DB, no clock side effects, easy to unit test.
 *
 * A timer document always stores:
 *  - status: 'running' | 'paused' | 'stopped'
 *  - accumulatedMs: sum of all finished running segments
 *  - startedAt: start of the CURRENT running segment (null when not running)
 *  - pausedAt: when the current pause began (null when running)
 */

export type TimerStatus = 'running' | 'paused' | 'stopped';
export type TimerMode = 'stopwatch' | 'countdown' | 'pomodoro';

export interface TimerState {
  status: TimerStatus;
  accumulatedMs: number;
  startedAt: number | null;
  pausedAt: number | null;
}

/** Elapsed running/mixed time at instant now. */
export function elapsedMs(state: TimerState, now: number): number {
  const base = Math.max(0, state.accumulatedMs);
  if (state.status === 'running' && state.startedAt !== null) {
    return base + Math.max(0, now - state.startedAt);
  }
  return base;
}

/** Total wall time including the current pause. */
export function spanMs(state: TimerState, now: number): number {
  const base = Math.max(0, state.accumulatedMs);
  if (state.startedAt === null) return base;
  if (state.status === 'paused' && state.pausedAt !== null) return base + (state.pausedAt - state.startedAt);
  if (state.status === 'running') return base + (now - state.startedAt);
  return base;
}

export function startTimer(now: number): TimerState {
  return { status: 'running', accumulatedMs: 0, startedAt: now, pausedAt: null };
}

export function pauseTimer(state: TimerState, now: number): TimerState {
  if (state.status !== 'running' || state.startedAt === null) return state;
  const added = Math.max(0, now - state.startedAt);
  return { status: 'paused', accumulatedMs: state.accumulatedMs + added, startedAt: null, pausedAt: now };
}

export function resumeTimer(state: TimerState, now: number): TimerState {
  if (state.status !== 'paused') return state;
  return { status: 'running', accumulatedMs: state.accumulatedMs, startedAt: now, pausedAt: null };
}

export function stopTimer(state: TimerState, now: number): { state: TimerState; startedAtMs: number; endedAtMs: number } {
  if (state.status === 'stopped' || state.startedAt === null) {
    const anchor = state.accumulatedMs;
    return {
      state: { status: 'stopped', accumulatedMs: anchor, startedAt: null, pausedAt: null },
      startedAtMs: now - anchor,
      endedAtMs: now,
    };
  }
  const endedAtMs = now;
  const total = state.accumulatedMs + Math.max(0, now - state.startedAt);
  return {
    state: { status: 'stopped', accumulatedMs: total, startedAt: null, pausedAt: null },
    startedAtMs: endedAtMs - total,
    endedAtMs,
  };
}

/**
 * Countdown/pomodoro remaining time. Returns 0 when the target is reached.
 * `targetMs` is the length of one focus block (pomodoro) or the countdown total.
 */
export function remainingMs(state: TimerState, now: number, targetMs: number): number {
  return Math.max(0, targetMs - elapsedMs(state, now));
}

export function isTargetReached(state: TimerState, now: number, targetMs: number): boolean {
  return targetMs > 0 && elapsedMs(state, now) >= targetMs;
}

export interface PomodoroPhase {
  phase: 'focus' | 'break';
  index: number;
  startsInMs: number;
  remainingMs: number;
  targetMs: number;
}

/** Deterministic pomodoro plan from elapsed focus time. */
export function pomodoroPhase(
  elapsed: number,
  focusMs: number,
  breakMs: number,
  rounds = 4,
): PomodoroPhase {
  const cycle = focusMs + breakMs;
  const total = cycle * rounds;
  const pos = total > 0 ? elapsed % total : 0;
  const index = Math.floor(pos / cycle);
  const inCycle = pos - index * cycle;
  if (inCycle < focusMs) {
    return { phase: 'focus', index, startsInMs: inCycle, remainingMs: focusMs - inCycle, targetMs: focusMs };
  }
  return { phase: 'break', index, startsInMs: inCycle - focusMs, remainingMs: cycle - inCycle, targetMs: breakMs };
}

/** Format 3725 -> "1h 2m", 125 -> "2m 5s", 9 -> "9s". */
export function formatDuration(totalSec: number): string {
  const s = Math.max(0, Math.floor(totalSec));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  if (h > 0) return `${h}h ${m}m`;
  if (m > 0) return `${m}m ${sec}s`;
  return `${sec}s`;
}
