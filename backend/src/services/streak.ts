import { Types } from 'mongoose';
import { Pair, Session, StreakDay, User } from '../models';
import { localDateKey, startOfLocalDay } from '../utils/time';
import {
  evaluateStreakDay,
  minuteThresholdMet,
  previousDateKey,
  recomputeStreakFromKeys,
  type StreakEvaluation,
} from '../utils/streakRules';
import { AppError } from './errors';

export type { StreakEvaluation };
export { evaluateStreakDay, minuteThresholdMet, previousDateKey };

/** Total study seconds of one user on one local dateKey. */
export async function studySecondsOnDate(userId: Types.ObjectId, dateKey: string): Promise<number> {
  const rows = await Session.aggregate<{ total: number }>([
    { $match: { userId, dateKey } },
    { $group: { _id: null, total: { $sum: '$seconds' } } },
  ]);
  return rows[0]?.total ?? 0;
}

export async function todayStudySeconds(userId: Types.ObjectId, tz: string, now = Date.now()): Promise<number> {
  return studySecondsOnDate(userId, localDateKey(now, tz));
}

/**
 * Idempotent: writes (or rewrites) the StreakDay row and recalculates
 * pair.streakCount. Safe to call from cron and from any request.
 */
export async function computeStreakForPairDate(
  pairId: Types.ObjectId,
  dateKey: string,
): Promise<StreakEvaluation | null> {
  const pair = await Pair.findById(pairId);
  if (!pair || pair.status !== 'active') return null;

  const a = await studySecondsOnDate(pair.userAId, dateKey);
  const b = await studySecondsOnDate(pair.userBId, dateKey);
  const ev = evaluateStreakDay({
    dateKey,
    aSeconds: a,
    bSeconds: b,
    aMinMinutes: pair.minDailyMinutes,
    bMinMinutes: pair.minDailyMinutesB ?? pair.minDailyMinutes,
  });

  const existing = await StreakDay.findOne({ pairId, dateKey }).lean();
  // A day that was already frozen stays frozen, even if a later sync adds time.
  const frozen = existing?.frozen === true;
  await StreakDay.updateOne(
    { pairId, dateKey },
    {
      $set: {
        aSeconds: ev.aSeconds,
        bSeconds: ev.bSeconds,
        met: ev.met || frozen,
        frozen,
        computedAt: new Date(),
      },
    },
    { upsert: true },
  );

  const streak = await recomputeStreakCount(pairId, dateKey);
  if (ev.met && pair.lastMetDateKey !== dateKey) {
    await Pair.updateOne({ _id: pairId, lastMetDateKey: { $ne: dateKey } }, { $set: { lastMetDateKey: dateKey } });
  }
  await Pair.updateOne({ _id: pairId }, { $set: { streakCount: streak } });
  return ev;
}

/** Load met/frozen days and count the current run. */
export async function recomputeStreakCount(pairId: Types.ObjectId, untilDateKey: string): Promise<number> {
  const rows = await StreakDay.find({
    pairId,
    dateKey: { $lte: untilDateKey },
    $or: [{ met: true }, { frozen: true }],
  })
    .sort({ dateKey: -1 })
    .limit(400)
    .lean();
  return recomputeStreakFromKeys(new Set(rows.map((r) => r.dateKey)), untilDateKey);
}

/**
 * Use one streak freeze on `dateKey`. Freezes are limited per calendar month.
 */
export async function useStreakFreeze(pairId: Types.ObjectId, dateKey: string): Promise<{ ok: boolean; used: number }> {
  const pair = await Pair.findById(pairId);
  if (!pair) throw new AppError(404, 'Pair not found');
  const monthKey = dateKey.slice(0, 7);
  const owner = await User.findById(pair.userAId).select('streakFreezesPerMonth').lean();
  const budget = owner?.streakFreezesPerMonth ?? 2;

  if (pair.freezeMonthKey !== monthKey) {
    pair.freezeMonthKey = monthKey;
    pair.freezesUsedThisMonth = 0;
  }
  if (pair.freezesUsedThisMonth >= budget) return { ok: false, used: pair.freezesUsedThisMonth };

  const day = await StreakDay.findOne({ pairId, dateKey });
  if (!day || day.met) return { ok: false, used: pair.freezesUsedThisMonth };

  day.frozen = true;
  day.met = true;
  await day.save();
  pair.freezesUsedThisMonth += 1;
  await pair.save();
  await computeStreakForPairDate(pairId, dateKey);
  return { ok: true, used: pair.freezesUsedThisMonth };
}

export async function activePairsOf(userId: Types.ObjectId) {
  return Pair.find({ status: 'active', $or: [{ userAId: userId }, { userBId: userId }] });
}

export async function activePairOf(userId: Types.ObjectId) {
  return Pair.findOne({ status: 'active', $or: [{ userAId: userId }, { userBId: userId }] }).sort({ createdAt: -1 });
}

export interface ChatLockState {
  paired: boolean;
  pairId: string | null;
  unlocked: boolean;
  minMinutes: number;
  todaySeconds: number;
  remainingSeconds: number;
  localDate: string;
  partnerId: string | null;
}

/**
 * The one place that decides if chat is allowed. Used by REST and sockets.
 * The limit is enforced on the SERVER, never only in the app.
 */
export async function chatLockState(userId: Types.ObjectId, now = Date.now()): Promise<ChatLockState> {
  const user = await User.findById(userId).select('timezone').lean();
  const tz = user?.timezone ?? 'UTC';
  const pair = await activePairOf(userId);
  const dateKey = localDateKey(now, tz);
  if (!pair) {
    return {
      paired: false,
      pairId: null,
      unlocked: false,
      minMinutes: 0,
      todaySeconds: 0,
      remainingSeconds: 0,
      localDate: dateKey,
      partnerId: null,
    };
  }
  const isA = String(pair.userAId) === String(userId);
  const minMinutes = isA ? pair.minDailyMinutes : pair.minDailyMinutesB ?? pair.minDailyMinutes;
  const partnerId = isA ? pair.userBId : pair.userAId;
  const todaySeconds = await studySecondsOnDate(userId, dateKey);
  const unlocked = (isA ? pair.unlockDateA : pair.unlockDateB) === dateKey || minuteThresholdMet(todaySeconds, minMinutes);
  return {
    paired: true,
    pairId: String(pair._id),
    unlocked,
    minMinutes,
    todaySeconds,
    remainingSeconds: unlocked ? 0 : Math.max(0, minMinutes * 60 - todaySeconds),
    localDate: dateKey,
    partnerId: String(partnerId),
  };
}

export async function assertChatUnlocked(userId: Types.ObjectId, now = Date.now()): Promise<ChatLockState> {
  const state = await chatLockState(userId, now);
  if (!state.paired) throw new AppError(403, 'Chat needs an active study pair');
  if (!state.unlocked) {
    throw new AppError(423, "Chat locked until today's study minimum is met", {
      todaySeconds: state.todaySeconds,
      minMinutes: state.minMinutes,
      remainingSeconds: state.remainingSeconds,
    });
  }
  return state;
}

/** Local-day start used by cron to find "just passed midnight" users. */
export function localDayStart(now: number, tz: string): number {
  return startOfLocalDay(now, tz);
}
