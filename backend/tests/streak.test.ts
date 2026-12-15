import test from 'node:test';
import assert from 'node:assert/strict';
import {
  evaluateStreakDay,
  minuteThresholdMet,
  previousDateKey,
  recomputeStreakFromKeys,
} from '../src/utils/streakRules';

test('streak day needs BOTH users to hit the minimum', () => {
  const base = { dateKey: '2026-12-14', aMinMinutes: 180, bMinMinutes: 180 };

  const bothMet = evaluateStreakDay({ ...base, aSeconds: 180 * 60, bSeconds: 200 * 60 });
  assert.equal(bothMet.met, true);

  const onlyA = evaluateStreakDay({ ...base, aSeconds: 300 * 60, bSeconds: 60 * 60 });
  assert.equal(onlyA.aMet, true);
  assert.equal(onlyA.bMet, false);
  assert.equal(onlyA.met, false);

  const oneSecondShort = evaluateStreakDay({ ...base, aSeconds: 180 * 60 - 1, bSeconds: 180 * 60 });
  assert.equal(oneSecondShort.met, false);
});

test('different minimums are respected per user', () => {
  const ev = evaluateStreakDay({
    dateKey: '2026-12-14',
    aSeconds: 120 * 60,
    bSeconds: 120 * 60,
    aMinMinutes: 60,
    bMinMinutes: 180,
  });
  assert.equal(ev.aMet, true);
  assert.equal(ev.bMet, false);
  assert.equal(ev.met, false);
});

test('chat lock rule is the same threshold check', () => {
  assert.equal(minuteThresholdMet(3 * 3600, 180), true);
  assert.equal(minuteThresholdMet(2 * 3600 + 3599, 180), false);
  assert.equal(minuteThresholdMet(0, 0), true, 'a zero minimum never blocks');
});

test('previousDateKey crosses month and year boundaries', () => {
  assert.equal(previousDateKey('2026-03-01'), '2026-02-28');
  assert.equal(previousDateKey('2026-01-01'), '2025-12-31');
  assert.equal(previousDateKey('2024-03-01'), '2024-02-29', 'leap year');
});

test('streak count walks back over met and frozen days only', () => {
  const met = ['2026-12-14', '2026-12-13', '2026-12-12'];
  assert.equal(recomputeStreakFromKeys(new Set(met), '2026-12-14'), 3);

  const withGap = new Set(['2026-12-14', '2026-12-13', '2026-12-11']);
  assert.equal(recomputeStreakFromKeys(withGap, '2026-12-14'), 2);

  assert.equal(recomputeStreakFromKeys(new Set<string>(), '2026-12-14'), 0);
});
