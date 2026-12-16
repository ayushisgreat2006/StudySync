import cron from 'node-cron';
import type { Server } from 'socket.io';
import { Call, Device, Message, Pair, User } from '../models';
import { computeStreakForPairDate } from '../services/streak';
import { localDateKey, previousDateKeyString } from '../utils/dateKey';
import { emitToPair, pairRoom } from '../realtime/hub';
import { AppNotification } from '../models';
import { sendGeneric } from '../services/fcm';

/**
 * Streak sweep. Idempotent: writing the same StreakDay twice is harmless.
 * Catches every pair whose users just crossed local midnight, plus a
 * repair pass for the last 3 days (missed cron runs after a Render sleep).
 */
export async function runStreakSweep(now = Date.now()): Promise<{ pairs: number; days: number }> {
  const pairs = await Pair.find({ status: 'active' }).lean();
  let days = 0;
  for (const pair of pairs) {
    const users = await User.find({ _id: { $in: [pair.userAId, pair.userBId] } }).select('timezone').lean();
    const zones = new Set(users.map((u) => u.timezone || 'UTC'));
    for (const tz of zones) {
      let cursor = localDateKey(now, tz);
      for (let i = 0; i < 3; i += 1) {
        await computeStreakForPairDate(pair._id, cursor);
        days += 1;
        cursor = previousDateKeyString(cursor);
      }
    }
  }
  return { pairs: pairs.length, days };
}

/** Ring timeout: a call that is still ringing after 45 s is missed. */
export async function expireRingingCalls(now = Date.now()): Promise<number> {
  const stale = await Call.find({ status: 'ringing', startedAt: { $lt: new Date(now - 45_000) } }).lean();
  for (const call of stale) {
    const result = await Call.updateOne({ _id: call._id, status: 'ringing' }, { $set: { status: 'missed', endedAt: new Date(now) } });
    if (!result.modifiedCount) continue;
    emitToPair(String(call.pairId), 'call:end', { callId: String(call._id), reason: 'missed' });
  }
  return stale.length;
}

/** Warning push before local midnight when a user is short of the minimum. */
export async function sendStreakWarnings(now = Date.now()): Promise<number> {
  const pairs = await Pair.find({ status: 'active' }).lean();
  let sent = 0;
  for (const pair of pairs) {
    const users = await User.find({ _id: { $in: [pair.userAId, pair.userBId] } }).select('timezone').lean();
    for (const user of users) {
      const dateKey = localDateKey(now, user.timezone || 'UTC');
      const exists = await AppNotification.findOne({
        userId: user._id,
        type: 'streak_warning',
        'data.dateKey': dateKey,
      }).lean();
      if (exists) continue;
      const ev = await computeStreakForPairDate(pair._id, dateKey);
      if (!ev || ev.met) continue;
      if (ev.aMet && ev.bMet) continue;
      await AppNotification.create({
        userId: user._id,
        type: 'streak_warning',
        title: 'Study reminder',
        body: 'Your pair streak is at risk today. Study now to keep it.',
        data: { dateKey, pairId: String(pair._id) },
        expiresAt: new Date(now + 7 * 24 * 3600 * 1000),
      });
      await sendGeneric(String(user._id), 'Study reminder', 'Your pair streak is at risk today.');
      sent += 1;
    }
  }
  return sent;
}

/** Retention: stamp `expiresAt` on old messages so the TTL index deletes them. */
export async function applyMessageRetention(now = Date.now()): Promise<number> {
  const cutoff = new Date(now - 30 * 24 * 3600 * 1000);
  const result = await Message.updateMany(
    { createdAt: { $lt: cutoff }, expiresAt: null },
    { $set: { expiresAt: new Date(now) } },
  );
  return result.modifiedCount ?? 0;
}

/** Old, unused devices are pruned after 90 days to save Mongo space. */
export async function pruneDevices(now = Date.now()): Promise<number> {
  const result = await Device.deleteMany({ lastActiveAt: { $lt: new Date(now - 90 * 24 * 3600 * 1000) }, revoked: true });
  return result.deletedCount ?? 0;
}

export function startCron(io: Server): void {
  cron.schedule('*/15 * * * *', () => {
    runStreakSweep()
      .then(({ pairs }) => {
        if (pairs > 0) io.emit('stats:updated', { at: Date.now(), source: 'cron' });
      })
      .catch((err) => console.error('[cron] streak sweep failed:', (err as Error).message));
  });

  cron.schedule('* * * * *', () => {
    expireRingingCalls()
      .then((n) => {
        if (n > 0) console.log(`[cron] expired ${n} ringing calls`);
      })
      .catch((err) => console.error('[cron] call expiry failed:', (err as Error).message));
  });

  cron.schedule('0 22 * * *', () => {
    sendStreakWarnings().catch((err) => console.error('[cron] warnings failed:', (err as Error).message));
  });

  cron.schedule('0 4 * * *', () => {
    pruneDevices().catch((err) => console.error('[cron] prune failed:', (err as Error).message));
  });

  cron.schedule('30 3 * * *', () => {
    applyMessageRetention().catch((err) => console.error('[cron] retention failed:', (err as Error).message));
  });

  console.log('[cron] jobs started');
  void pairRoom;
}
