import test from 'node:test';
import assert from 'node:assert/strict';
import {
  elapsedMs,
  formatDuration,
  pauseTimer,
  pomodoroPhase,
  remainingMs,
  resumeTimer,
  startTimer,
  stopTimer,
} from '../src/utils/timerMath';
import { localDateKey, splitByLocalDay, nextLocalMidnight } from '../src/utils/time';

test('stopwatch elapsed grows with the clock only', () => {
  const t0 = Date.UTC(2026, 0, 1, 10, 0, 0);
  const state = startTimer(t0);
  assert.equal(elapsedMs(state, t0), 0);
  assert.equal(elapsedMs(state, t0 + 90_000), 90_000);
});

test('pause freezes elapsed time and resume continues it', () => {
  const t0 = Date.UTC(2026, 0, 1, 10, 0, 0);
  let state = startTimer(t0);
  state = pauseTimer(state, t0 + 60_000);
  assert.equal(elapsedMs(state, t0 + 60_000), 60_000);
  assert.equal(elapsedMs(state, t0 + 600_000), 60_000, 'time while paused does not count');
  state = resumeTimer(state, t0 + 600_000);
  assert.equal(elapsedMs(state, t0 + 630_000), 90_000);
});

test('stopping after a pause keeps only active time', () => {
  const t0 = Date.UTC(2026, 0, 1, 10, 0, 0);
  let state = startTimer(t0);
  state = pauseTimer(state, t0 + 30_000);
  state = resumeTimer(state, t0 + 300_000);
  const { state: stopped, startedAtMs, endedAtMs } = stopTimer(state, t0 + 330_000);
  assert.equal(stopped.accumulatedMs, 60_000);
  assert.equal(endedAtMs - startedAtMs, 60_000);
  assert.equal(remainingMs(stopped, t0 + 999_999, 3_600_000), 3_540_000);
});

test('countdown remaining never goes below zero', () => {
  const t0 = Date.UTC(2026, 0, 1, 10, 0, 0);
  const state = startTimer(t0);
  assert.equal(remainingMs(state, t0 + 25 * 60_000, 25 * 60_000), 0);
  assert.equal(remainingMs(state, t0 + 10 * 60_000, 25 * 60_000), 15 * 60_000);
});

test('pomodoro alternates focus and break blocks', () => {
  const focus = 25 * 60_000;
  const brk = 5 * 60_000;
  assert.equal(pomodoroPhase(0, focus, brk).phase, 'focus');
  assert.equal(pomodoroPhase(focus + 1000, focus, brk).phase, 'break');
  assert.equal(pomodoroPhase(focus + brk + 1000, focus, brk).phase, 'focus');
  assert.equal(pomodoroPhase(focus + brk + 1000, focus, brk).index, 1);
});

test('midnight split writes two local days', () => {
  const tz = 'Asia/Kolkata';
  // 22:30 local on 2026-03-10 to 01:30 local on 2026-03-11.
  const start = Date.UTC(2026, 2, 10, 17, 0, 0); // 22:30 IST
  const end = Date.UTC(2026, 2, 10, 20, 0, 0); // 01:30 IST next day
  const slices = splitByLocalDay(start, end, tz);
  assert.equal(slices.length, 2);
  assert.equal(slices[0].dateKey, '2026-03-10');
  assert.equal(slices[0].seconds, 5400);
  assert.equal(slices[1].dateKey, '2026-03-11');
  assert.equal(slices[1].seconds, 5400);
});

test('local midnight boundary is exact in a non-UTC zone', () => {
  const tz = 'America/New_York';
  const start = Date.UTC(2026, 5, 1, 12, 0, 0);
  const boundary = nextLocalMidnight(start, tz);
  assert.equal(localDateKey(boundary - 1000, tz), '2026-06-01');
  assert.equal(localDateKey(boundary + 1000, tz), '2026-06-02');
});

test('formatDuration is human readable', () => {
  assert.equal(formatDuration(0), '0s');
  assert.equal(formatDuration(125), '2m 5s');
  assert.equal(formatDuration(3725), '1h 2m');
});
