import { Router } from 'express';
import { z } from 'zod';
import { Types } from 'mongoose';
import { Pair, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { chatLockState, computeStreakForPairDate, useStreakFreeze } from '../services/streak';
import { localDateKey } from '../utils/dateKey';
import { emitToPair, emitToUser } from '../realtime/hub';

export const pairsRouter = Router();

async function myActivePair(userId: string) {
  return Pair.findOne({ status: 'active', $or: [{ userAId: userId }, { userBId: userId }] }).sort({ createdAt: -1 });
}

async function myPendingPair(userId: string) {
  return Pair.findOne({ status: 'pending', $or: [{ userAId: userId }, { userBId: userId }] }).sort({ createdAt: -1 });
}

async function partnerOf(pair: { userAId: Types.ObjectId; userBId: Types.ObjectId }, userId: string) {
  const partnerId = String(pair.userAId) === userId ? pair.userBId : pair.userAId;
  return User.findById(partnerId).select('displayName username lastSeenAt settings.showPresence isDummy').lean();
}

pairsRouter.get(
  '/me',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const now = Date.now();
    const user = await User.findById(userId).select('timezone streakFreezesPerMonth').lean();
    const tz = user?.timezone ?? 'UTC';
    const today = localDateKey(now, tz);

    const pair = await myActivePair(userId);
    if (!pair) {
      const pending = await myPendingPair(userId);
      let pendingInfo = null;
      if (pending) {
        const partner = await partnerOf(pending, userId);
        pendingInfo = {
          pairId: String(pending._id),
          partner: partner ? { id: String(partner._id), displayName: partner.displayName, username: partner.username } : null,
          incoming: String(pending.requestedBy) !== userId,
          proposedMinutes: pending.minDailyMinutes,
        };
      }
      res.json({ pair: null, pending: pendingInfo, lock: await chatLockState(new Types.ObjectId(userId), now) });
      return;
    }

    await computeStreakForPairDate(pair._id, today);
    const partner = await partnerOf(pair, userId);
    const isA = String(pair.userAId) === userId;
    const mine = isA ? pair.minDailyMinutes : pair.minDailyMinutesB ?? pair.minDailyMinutes;
    const theirs = isA ? pair.minDailyMinutesB ?? pair.minDailyMinutes : pair.minDailyMinutes;

    res.json({
      pair: {
        id: String(pair._id),
        status: pair.status,
        partner: partner
          ? {
              id: String(partner._id),
              displayName: partner.displayName,
              username: partner.username,
              lastSeenAt: partner.settings?.showPresence === false ? null : partner.lastSeenAt,
            }
          : null,
        myMinMinutes: mine,
        partnerMinMinutes: theirs,
        pendingMinMinutes: pair.pendingMinDailyMinutes,
        pendingChangeByMe: pair.pendingMinuteChangeBy ? String(pair.pendingMinuteChangeBy) === userId : false,
        streak: pair.streakCount,
        lastMetDateKey: pair.lastMetDateKey,
        freezesUsed: pair.freezesUsedThisMonth,
        freezeBudget: user?.streakFreezesPerMonth ?? 2,
      },
      lock: await chatLockState(new Types.ObjectId(userId), now),
      serverNow: now,
    });
  }),
);

const requestSchema = z.object({
  username: z.string().min(3).max(24).optional(),
  email: z.string().email().optional(),
  minMinutes: z.number().int().min(10).max(1440).default(180),
});

pairsRouter.post(
  '/request',
  requireAuth,
  validate(requestSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof requestSchema>;
    if (!body.username && !body.email) throw new AppError(400, 'Give a username or an email');

    const me = await User.findById(userId).lean();
    if (!me) throw new AppError(404, 'User not found');

    const target = await User.findOne(
      body.username ? { username: body.username.toLowerCase() } : { email: (body.email ?? '').toLowerCase() },
    ).lean();
    if (!target) throw new AppError(404, 'No such user');
    if (String(target._id) === userId) throw new AppError(400, 'You cannot pair with yourself');

    const mine = await myActivePair(userId);
    if (mine) throw new AppError(409, 'You already have an active pair');
    const pendingMine = await myPendingPair(userId);
    if (pendingMine) throw new AppError(409, 'You already have a pending request');

    // If the other user already asked me, accept it instead of nesting requests.
    const reverse = await Pair.findOne({
      status: 'pending',
      userAId: target._id,
      userBId: new Types.ObjectId(userId),
    });
    if (reverse) {
      reverse.status = 'active';
      reverse.userAId = new Types.ObjectId(userId);
      reverse.userBId = target._id;
      reverse.minDailyMinutes = Math.max(reverse.minDailyMinutes, body.minMinutes);
      reverse.minDailyMinutesB = Math.max(reverse.minDailyMinutes, body.minMinutes);
      await reverse.save();
      emitToPair(String(reverse._id), 'pair:changed', { action: 'accepted', pairId: String(reverse._id) });
      emitToUser(String(target._id), 'pair:changed', { action: 'accepted', pairId: String(reverse._id) });
      res.status(201).json({ ok: true, accepted: true, pairId: String(reverse._id) });
      return;
    }

    const pair = await Pair.create({
      userAId: userId,
      userBId: target._id,
      status: 'pending',
      requestedBy: userId,
      minDailyMinutes: body.minMinutes,
      minDailyMinutesB: body.minMinutes,
    });
    emitToUser(String(target._id), 'pair:changed', {
      action: 'requested',
      pairId: String(pair._id),
      from: me.displayName,
    });
    res.status(201).json({ ok: true, pairId: String(pair._id), status: 'pending' });
  }),
);

const pairIdSchema = z.object({ pairId: z.string().min(1) });

pairsRouter.post(
  '/accept',
  requireAuth,
  validate(pairIdSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof pairIdSchema>;
    const pair = await Pair.findById(body.pairId);
    if (!pair || pair.status !== 'pending') throw new AppError(404, 'No pending request');
    if (String(pair.requestedBy) === userId) throw new AppError(400, 'You asked, the other person must accept');
    if (String(pair.userAId) !== userId && String(pair.userBId) !== userId) throw new AppError(403, 'Not your request');

    const myActive = await myActivePair(userId);
    if (myActive) throw new AppError(409, 'You already have an active pair');

    pair.status = 'active';
    await pair.save();
    emitToPair(String(pair._id), 'pair:changed', { action: 'accepted', pairId: String(pair._id) });
    res.json({ ok: true });
  }),
);

pairsRouter.post(
  '/decline',
  requireAuth,
  validate(pairIdSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof pairIdSchema>;
    const pair = await Pair.findById(body.pairId);
    if (!pair || pair.status !== 'pending') throw new AppError(404, 'No pending request');
    if (String(pair.userAId) !== userId && String(pair.userBId) !== userId) throw new AppError(403, 'Not your request');
    pair.status = 'ended';
    await pair.save();
    emitToPair(String(pair._id), 'pair:changed', { action: 'declined', pairId: String(pair._id) });
    res.json({ ok: true });
  }),
);

/** Propose a new minimum. Both users must agree: the other one must accept. */
pairsRouter.post(
  '/unlock-partner',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const pair = await myActivePair(userId);
    if (!pair) throw new AppError(404, 'No active pair');
    const toB = String(pair.userAId) === userId;
    const recipient = toB ? pair.userBId : pair.userAId;
    const partner = await User.findById(recipient).select('timezone').lean();
    if (!partner) throw new AppError(404, 'Partner not found');
    const day = localDateKey(Date.now(), partner.timezone ?? 'UTC');
    const result = await Pair.updateOne({ _id: pair._id, status: 'active' },
      { $set: { [toB ? 'unlockDateB' : 'unlockDateA']: day } });
    if (!result.matchedCount) throw new AppError(409, 'Pair changed');
    emitToUser(String(recipient), 'pair:changed', { action: 'chat:unlocked' });
    res.json({ ok: true, day });
  }),
);

const minSchema = z.object({ minutes: z.number().int().min(10).max(1440) });

pairsRouter.post(
  '/minimum',
  requireAuth,
  validate(minSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof minSchema>;
    const pair = await myActivePair(userId);
    if (!pair) throw new AppError(404, 'No active pair');
    pair.pendingMinDailyMinutes = body.minutes;
    pair.pendingMinuteChangeBy = new Types.ObjectId(userId);
    await pair.save();
    emitToPair(String(pair._id), 'pair:changed', { action: 'minimum:proposed', pairId: String(pair._id), minutes: body.minutes });
    res.json({ ok: true, pending: body.minutes });
  }),
);

pairsRouter.post(
  '/minimum/accept',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const pair = await myActivePair(userId);
    if (!pair) throw new AppError(404, 'No active pair');
    if (pair.pendingMinDailyMinutes === null) throw new AppError(400, 'No pending change');
    if (pair.pendingMinuteChangeBy && String(pair.pendingMinuteChangeBy) === userId) {
      throw new AppError(400, 'The other person must accept your change');
    }
    pair.minDailyMinutes = pair.pendingMinDailyMinutes;
    pair.minDailyMinutesB = pair.pendingMinDailyMinutes;
    pair.pendingMinDailyMinutes = null;
    pair.pendingMinuteChangeBy = null;
    await pair.save();
    emitToPair(String(pair._id), 'pair:changed', { action: 'minimum:accepted', pairId: String(pair._id) });
    res.json({ ok: true, minMinutes: pair.minDailyMinutes });
  }),
);

const freezeSchema = z.object({ dateKey: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional() });

pairsRouter.post(
  '/freeze',
  requireAuth,
  validate(freezeSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof freezeSchema>;
    const pair = await myActivePair(userId);
    if (!pair) throw new AppError(404, 'No active pair');
    const user = await User.findById(userId).select('timezone').lean();
    const dateKey = body.dateKey ?? localDateKey(Date.now(), user?.timezone ?? 'UTC');
    const result = await useStreakFreeze(pair._id, dateKey);
    if (!result.ok) throw new AppError(400, 'No freeze left this month, or today was already met');
    emitToPair(String(pair._id), 'pair:changed', { action: 'freeze:used', pairId: String(pair._id), dateKey });
    res.json({ ok: true, used: result.used });
  }),
);

pairsRouter.delete(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const pair = await myActivePair(userId);
    if (!pair) throw new AppError(404, 'No active pair');
    pair.status = 'ended';
    await pair.save();
    emitToPair(String(pair._id), 'pair:changed', { action: 'ended', pairId: String(pair._id) });
    res.json({ ok: true });
  }),
);
