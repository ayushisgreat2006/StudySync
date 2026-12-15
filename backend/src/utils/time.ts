/**
 * Timezone helpers. Everything is pure and unit-testable.
 * A "dateKey" is the user's local calendar day in the form YYYY-MM-DD.
 */

function partsOf(ts: number, tz: string): Record<string, number> {
  const fmt = new Intl.DateTimeFormat('en-US', {
    timeZone: tz,
    hour12: false,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
  const parts = fmt.formatToParts(new Date(ts));
  const out: Record<string, number> = {};
  for (const p of parts) {
    if (p.type !== 'literal') out[p.type] = Number(p.value);
  }
  if (out.hour === 24) out.hour = 0;
  return out;
}

/** Offset in ms between the zone's wall clock and UTC at instant ts. */
export function tzOffsetMs(ts: number, tz: string): number {
  const p = partsOf(ts, tz);
  const asUtc = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  return asUtc - Math.floor(ts / 1000) * 1000;
}

export function isValidTimezone(tz: string): boolean {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

/** Local calendar day of an instant, e.g. "2026-12-14". */
export function localDateKey(ts: number, tz: string): string {
  const p = partsOf(ts, tz);
  const y = String(p.year).padStart(4, '0');
  const m = String(p.month).padStart(2, '0');
  const d = String(p.day).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** Instant of 00:00 local time for the day that follows ts. */
export function nextLocalMidnight(ts: number, tz: string): number {
  const off = tzOffsetMs(ts, tz);
  const wall = ts + off;
  const d = new Date(wall);
  const nextWallMidnight = Date.UTC(
    d.getUTCFullYear(),
    d.getUTCMonth(),
    d.getUTCDate() + 1,
  );
  // Refine twice because the offset can change across a DST boundary.
  let candidate = nextWallMidnight - tzOffsetMs(nextWallMidnight - off, tz);
  candidate = nextWallMidnight - tzOffsetMs(candidate, tz);
  return candidate;
}

export function startOfLocalDay(ts: number, tz: string): number {
  const off = tzOffsetMs(ts, tz);
  const wall = ts + off;
  const d = new Date(wall);
  const wallMidnight = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
  let candidate = wallMidnight - tzOffsetMs(wallMidnight - off, tz);
  candidate = wallMidnight - tzOffsetMs(candidate, tz);
  return candidate;
}

export interface DaySlice {
  dateKey: string;
  startMs: number;
  endMs: number;
  seconds: number;
}

/**
 * Split [startMs, endMs) into one slice per local day.
 * A session from 22:30 to 01:30 becomes two slices with different dateKeys.
 */
export function splitByLocalDay(startMs: number, endMs: number, tz: string): DaySlice[] {
  if (!Number.isFinite(startMs) || !Number.isFinite(endMs) || endMs <= startMs) return [];
  const slices: DaySlice[] = [];
  let cursor = startMs;
  let guard = 0;
  while (cursor < endMs && guard < 400) {
    guard += 1;
    const boundary = Math.min(nextLocalMidnight(cursor, tz), endMs);
    const seconds = Math.max(0, Math.floor((boundary - cursor) / 1000));
    if (seconds > 0) {
      slices.push({
        dateKey: localDateKey(cursor, tz),
        startMs: cursor,
        endMs: boundary,
        seconds,
      });
    }
    cursor = boundary;
  }
  return slices;
}

/** Seconds of [startMs, endMs) that fall inside the local day of `dayRef`. */
export function secondsOnLocalDay(startMs: number, endMs: number, dayRef: number, tz: string): number {
  const key = localDateKey(dayRef, tz);
  return splitByLocalDay(startMs, endMs, tz)
    .filter((s) => s.dateKey === key)
    .reduce((a, b) => a + b.seconds, 0);
}

export { partsOf as localParts };
