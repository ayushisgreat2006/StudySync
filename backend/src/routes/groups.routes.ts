import { Router } from 'express';
import { z } from 'zod';
import crypto from 'crypto';
import { Types } from 'mongoose';
import { Group, Session, Timer, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { localDateKey, previousDateKeyString } from '../utils/dateKey';

export const groupsRouter = Router();

function makeCode(): string {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let out = '';
  const bytes = crypto.randomBytes(6);
  for (const b of bytes) out += alphabet[b % alphabet.length];
  return out;
}

async function requireMember(userId: string, groupId: string) {
  if (!Types.ObjectId.isValid(groupId)) throw new AppError(400, 'Bad group id');
  const group = await Group.findById(groupId);
  if (!group) throw new AppError(404, 'Group not found');
  if (!group.memberIds.some((m) => String(m) === userId)) throw new AppError(403, 'Not a group member');
  return group;
}

groupsRouter.get(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const groups = await Group.find({ memberIds: userId }).sort({ createdAt: -1 }).lean();
    res.json({
      groups: groups.map((g) => ({
        id: String(g._id),
        name: g.name,
        inviteCode: String(g.ownerId) === userId ? g.inviteCode : undefined,
        members: g.memberIds.length,
        owner: String(g.ownerId) === userId,
      })),
    });
  }),
);

const createSchema = z.object({ name: z.string().min(1).max(60) });

groupsRouter.post(
  '/',
  requireAuth,
  validate(createSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof createSchema>;
    let inviteCode = makeCode();
    for (let i = 0; i < 5; i += 1) {
      const clash = await Group.findOne({ inviteCode }).lean();
      if (!clash) break;
      inviteCode = makeCode();
    }
    const group = await Group.create({
      name: body.name,
      inviteCode,
      ownerId: userId,
      memberIds: [userId],
    });
    res.status(201).json({ group: { id: String(group._id), name: group.name, inviteCode }, });
  }),
);

const joinSchema = z.object({ inviteCode: z.string().min(4).max(12) });

groupsRouter.post(
  '/join',
  requireAuth,
  validate(joinSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof joinSchema>;
    const group = await Group.findOne({ inviteCode: body.inviteCode.toUpperCase().trim() });
    if (!group) throw new AppError(404, 'Wrong invite code');
    if (group.memberIds.some((m) => String(m) === userId)) {
      res.json({ ok: true, group: { id: String(group._id), name: group.name } });
      return;
    }
    if (group.memberIds.length >= 50) throw new AppError(400, 'Group is full');
    group.memberIds.push(new Types.ObjectId(userId));
    await group.save();
    res.json({ ok: true, group: { id: String(group._id), name: group.name } });
  }),
);

/** Member list: name, today's time, live "studying now". */
groupsRouter.get(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const group = await requireMember(userId, req.params.id);
    const tz = (await User.findById(userId).select('timezone').lean())?.timezone ?? 'UTC';
    const today = localDateKey(Date.now(), tz);
    const week = [today, previousDateKeyString(today)];

    const users = await User.find({ _id: { $in: group.memberIds } })
      .select('displayName username timezone isDummy settings.showPresence lastSeenAt')
      .lean();
    const ids = users.map((u) => u._id);

    const [todayRows, weekRows, activeTimers] = await Promise.all([
      Session.aggregate<{ _id: Types.ObjectId; total: number }>([
        { $match: { userId: { $in: ids }, dateKey: today } },
        { $group: { _id: '$userId', total: { $sum: '$seconds' } } },
      ]),
      Session.aggregate<{ _id: Types.ObjectId; total: number }>([
        { $match: { userId: { $in: ids }, dateKey: { $in: week } } },
        { $group: { _id: '$userId', total: { $sum: '$seconds' } } },
      ]),
      Timer.find({ userId: { $in: ids }, active: true, status: 'running' })
        .select('userId startedAt subjectId')
        .lean(),
    ]);

    const todayMap = new Map(todayRows.map((r) => [String(r._id), r.total]));
    const weekMap = new Map(weekRows.map((r) => [String(r._id), r.total]));
    const liveMap = new Map(activeTimers.map((t) => [String(t.userId), t]));

    const members = users.map((u) => {
      const live = liveMap.get(String(u._id));
      return {
        userId: String(u._id),
        displayName: u.displayName,
        username: u.username,
        todaySeconds: todayMap.get(String(u._id)) ?? 0,
        weekSeconds: weekMap.get(String(u._id)) ?? 0,
        studyingNow: Boolean(live),
        studyingSinceMs: live?.startedAt ? live.startedAt.getTime() : null,
        lastSeenAt: u.settings?.showPresence === false ? null : u.lastSeenAt,
      };
    });

    const byToday = [...members].sort((a, b) => b.todaySeconds - a.todaySeconds);
    const byWeek = [...members].sort((a, b) => b.weekSeconds - a.weekSeconds);

    res.json({
      group: { id: String(group._id), name: group.name, ownerId: String(group.ownerId) },
      members,
      studyingNow: members.filter((m) => m.studyingNow),
      leaderboardDaily: byToday,
      leaderboardWeekly: byWeek,
      serverNow: Date.now(),
    });
  }),
);

groupsRouter.delete(
  '/:id/leave',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const group = await requireMember(userId, req.params.id);
    if (String(group.ownerId) === userId) throw new AppError(400, 'Owner cannot leave. Delete the group.');
    group.memberIds = group.memberIds.filter((m) => String(m) !== userId);
    await group.save();
    res.json({ ok: true });
  }),
);
