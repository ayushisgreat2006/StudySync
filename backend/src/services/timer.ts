import { Types } from 'mongoose';
import { Session, Timer, User } from '../models';
import type { TimerDoc } from '../models';
import { AppError } from './errors';
import { localDateKey, splitByLocalDay } from '../utils/time';
import { elapsedMs, pauseTimer, resumeTimer, type TimerState } from '../utils/timerMath';
import { emitToPair, emitToUser } from '../realtime/hub';
import { activePairOf } from './streak';
import { logEvent } from './events';

export interface TimerDraft {
  mode: 'stopwatch' | 'countdown' | 'pomodoro';
  targetMinutes: number;
  focusMinutes: number;
  breakMinutes: number;
  rounds: number;
  subjectId: string | null;
}

export function toState(doc: TimerDoc): TimerState {
  return {
    status: doc.status,
    accumulatedMs: doc.accumulatedMs,
    startedAt: doc.startedAt ? doc.startedAt.getTime() : null,
    pausedAt: doc.pausedAt ? doc.pausedAt.getTime() : null,
  };
}

export function timerView(doc: TimerDoc, now: number, tz: string) {
  const state = toState(doc);
  return {
    id: String(doc._id),
    subjectId: doc.subjectId ? String(doc.subjectId) : null,
    mode: doc.mode,
    targetMinutes: doc.targetMinutes,
    pomodoro: doc.pomodoro,
    status: doc.status,
    active: doc.active,
    elapsedMs: elapsedMs(state, now),
    startedAt: doc.startedAt ? doc.startedAt.toISOString() : null,
    startedAtMs: doc.startedAt ? doc.startedAt.getTime() : null,
    accumulatedMs: doc.accumulatedMs,
    pausedAt: doc.pausedAt ? doc.pausedAt.toISOString() : null,
    serverNow: now,
    localDate: localDateKey(now, tz),
  };
}

export async function getActiveTimer(userId: string): Promise<TimerDoc | null> {
  return Timer.findOne({ userId: new Types.ObjectId(userId), active: true });
}

/**
 * Start a timer. If another timer is active, the old one is saved first
 * (switching subjects must never lose time).
 */
export async function startTimer(userId: string, draft: TimerDraft, now = Date.now()): Promise<TimerDoc> {
  const uid = new Types.ObjectId(userId);
  const existing = await Timer.findOne({ userId: uid, active: true });
  if (existing) {
    if (existing.subjectId && String(existing.subjectId) === String(draft.subjectId ?? '')) {
      // Same subject: just resume/continue instead of creating a new session.
      if (existing.status === 'paused') {
        const state = resumeTimer(toState(existing), now);
        existing.status = 'running';
        existing.startedAt = new Date(now);
        existing.accumulatedMs = state.accumulatedMs;
        existing.pausedAt = null;
        await existing.save();
      }
      return existing;
    }
    await stopTimer(userId, now, 'server');
  }

  const doc = await Timer.create({
    userId: uid,
    subjectId: draft.subjectId ? new Types.ObjectId(draft.subjectId) : null,
    mode: draft.mode,
    targetMinutes: draft.targetMinutes,
    pomodoro: {
      focusMinutes: draft.focusMinutes,
      breakMinutes: draft.breakMinutes,
      rounds: draft.rounds,
    },
    status: 'running',
    active: true,
    accumulatedMs: 0,
    startedAt: new Date(now),
    pausedAt: null,
  });
  await afterTimerChange(userId, doc, now);
  return doc;
}

export async function pauseTimerDoc(userId: string, now = Date.now()): Promise<TimerDoc> {
  const doc = await getActiveTimer(userId);
  if (!doc) throw new AppError(404, 'No active timer');
  if (doc.status !== 'running') return doc;
  const state = pauseTimer(toState(doc), now);
  doc.status = 'paused';
  doc.accumulatedMs = state.accumulatedMs;
  doc.startedAt = null;
  doc.pausedAt = new Date(now);
  await doc.save();
  await afterTimerChange(userId, doc, now, 'timer:paused');
  return doc;
}

export async function resumeTimerDoc(userId: string, now = Date.now()): Promise<TimerDoc> {
  const doc = await getActiveTimer(userId);
  if (!doc) throw new AppError(404, 'No active timer');
  if (doc.status !== 'paused') return doc;
  const state = resumeTimer(toState(doc), now);
  doc.status = 'running';
  doc.accumulatedMs = state.accumulatedMs;
  doc.startedAt = new Date(now);
  doc.pausedAt = null;
  await doc.save();
  await afterTimerChange(userId, doc, now, 'timer:resumed');
  return doc;
}

export interface StopResult {
  seconds: number;
  slices: { dateKey: string; seconds: number }[];
  subjectId: string | null;
}

/**
 * Stop the active timer and write one Session row per local day.
 * A 22:30 -> 01:30 session becomes two rows with different dateKeys.
 */
export async function stopTimer(
  userId: string,
  now = Date.now(),
  source: 'server' | 'client-sync' = 'server',
  timerId?: string,
): Promise<StopResult> {
  const doc = await getActiveTimer(userId);
  if (!doc || (timerId && String(doc._id) !== timerId)) return { seconds: 0, slices: [], subjectId: null };

  const endMs = doc.pausedAt?.getTime() ?? now;
  const totalMs = elapsedMs(toState(doc), now);
  const startMs = endMs - totalMs;
  const user = await User.findById(userId).select('timezone').lean();
  const tz = user?.timezone ?? 'UTC';

  const slices = totalMs > 0 ? splitByLocalDay(startMs, endMs, tz) : [];
  if (slices.length > 0) {
    await Session.insertMany(
      slices.map((s) => ({
        userId: new Types.ObjectId(userId),
        subjectId: doc.subjectId ?? null,
        dateKey: s.dateKey,
        startedAt: new Date(s.startMs),
        endedAt: new Date(s.endMs),
        seconds: s.seconds,
        mode: doc.mode,
        source,
        clientId: `timer:${doc._id}:${s.dateKey}`,
      })),
      { ordered: false },
    ).catch((err: unknown) => {
      // Duplicate clientId on offline replay is fine (last-write-wins).
      const code = (err as { code?: number }).code;
      if (code !== 11000) throw err;
    });
  }

  doc.status = 'stopped';
  doc.active = false;
  doc.startedAt = null;
  doc.pausedAt = null;
  doc.accumulatedMs = totalMs;
  await doc.save();

  const result: StopResult = {
    seconds: Math.floor(totalMs / 1000),
    slices: slices.map((s) => ({ dateKey: s.dateKey, seconds: s.seconds })),
    subjectId: doc.subjectId ? String(doc.subjectId) : null,
  };
  await afterTimerChange(userId, doc, now, 'timer:stopped', result);
  return result;
}

async function afterTimerChange(
  userId: string,
  doc: TimerDoc,
  now: number,
  event = 'timer:started',
  extra?: unknown,
): Promise<void> {
  const user = await User.findById(userId).select('timezone').lean();
  const tz = user?.timezone ?? 'UTC';
  emitToUser(userId, event, { timer: timerView(doc, now, tz), serverNow: now, ...(extra ? { result: extra } : {}) });
  emitToUser(userId, 'stats:updated', { at: now });
  logEvent({ type: event, userId, at: now });
  const pair = await activePairOf(new Types.ObjectId(userId));
  if (pair) {
    emitToPair(
      String(pair._id),
      'presence:updated',
      { userId, studying: doc.active && doc.status === 'running', subjectId: doc.subjectId ? String(doc.subjectId) : null },
    );
  }
}
