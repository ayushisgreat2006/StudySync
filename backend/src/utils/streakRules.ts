/**
 * Pure streak rules. Shared by the API, the cron job and the tests.
 * No database access here, so every rule is easy to check.
 */

export interface StreakEvaluation {
  dateKey: string;
  aSeconds: number;
  bSeconds: number;
  aThreshold: number;
  bThreshold: number;
  aMet: boolean;
  bMet: boolean;
  met: boolean;
}

export function minuteThresholdMet(seconds: number, minMinutes: number): boolean {
  return seconds >= Math.max(0, minMinutes) * 60;
}

/** The streak continues only when BOTH users reach their own minimum. */
export function evaluateStreakDay(args: {
  dateKey: string;
  aSeconds: number;
  bSeconds: number;
  aMinMinutes: number;
  bMinMinutes: number;
}): StreakEvaluation {
  const aMet = minuteThresholdMet(args.aSeconds, args.aMinMinutes);
  const bMet = minuteThresholdMet(args.bSeconds, args.bMinMinutes);
  return {
    dateKey: args.dateKey,
    aSeconds: args.aSeconds,
    bSeconds: args.bSeconds,
    aThreshold: args.aMinMinutes * 60,
    bThreshold: args.bMinMinutes * 60,
    aMet,
    bMet,
    met: aMet && bMet,
  };
}

export function previousDateKey(dateKey: string): string {
  const [y, m, d] = dateKey.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  dt.setUTCDate(dt.getUTCDate() - 1);
  return `${dt.getUTCFullYear()}-${String(dt.getUTCMonth() + 1).padStart(2, '0')}-${String(
    dt.getUTCDate(),
  ).padStart(2, '0')}`;
}

/** Count consecutive days back from `untilDateKey` present in the set. */
export function recomputeStreakFromKeys(keys: Set<string>, untilDateKey: string): number {
  let count = 0;
  let cursor = untilDateKey;
  while (keys.has(cursor)) {
    count += 1;
    cursor = previousDateKey(cursor);
  }
  return count;
}
