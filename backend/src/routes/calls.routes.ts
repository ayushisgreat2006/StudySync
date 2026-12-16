import { Router } from 'express';
import { z } from 'zod';
import { Types } from 'mongoose';
import { Call, Pair, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { env } from '../config/env';
import { sendAlarmCall } from '../services/fcm';

export const callsRouter = Router();

/** Google STUN first, TURN from env only when configured. */
callsRouter.get(
  '/ice-servers',
  requireAuth,
  asyncHandler(async (_req, res) => {
    const iceServers: { urls: string | string[]; username?: string; credential?: string }[] = [
      { urls: 'stun:stun.l.google.com:19302' },
      { urls: 'stun:stun1.l.google.com:19302' },
    ];
    if (env.turnUrl) {
      iceServers.push({ urls: env.turnUrl, username: env.turnUsername, credential: env.turnCredential });
    }
    res.json({ iceServers, ttlSeconds: 3600 });
  }),
);

const inviteSchema = z.object({ video: z.boolean().default(false) });

/** REST fallback for call:invite. The socket path does the same work. */
callsRouter.post(
  '/invite',
  requireAuth,
  validate(inviteSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof inviteSchema>;
    const pair = await Pair.findOne({ status: 'active', $or: [{ userAId: userId }, { userBId: userId }] }).lean();
    if (!pair) throw new AppError(403, 'Only paired users can call');
    const calleeId = String(pair.userAId) === userId ? pair.userBId : pair.userAId;
    const caller = await User.findById(userId).select('displayName').lean();

    const call = await Call.create({
      pairId: pair._id,
      callerId: userId,
      calleeId,
      video: body.video,
      status: 'ringing',
      startedAt: new Date(),
      expiresAt: new Date(Date.now() + 45_000),
    });

    void sendAlarmCall(String(calleeId), {
      callId: String(call._id),
      callerName: caller?.displayName ?? 'Student',
      video: body.video,
      pairId: String(pair._id),
    });

    res.status(201).json({ callId: String(call._id), ringSeconds: 45 });
  }),
);

callsRouter.get(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    if (!Types.ObjectId.isValid(req.params.id)) throw new AppError(400, 'Bad call id');
    const call = await Call.findById(req.params.id).lean();
    if (!call) throw new AppError(404, 'Call not found');
    if (String(call.callerId) !== userId && String(call.calleeId) !== userId) throw new AppError(403, 'Not your call');
    res.json({
      call: {
        id: String(call._id),
        callerId: String(call.callerId),
        calleeId: String(call.calleeId),
        video: call.video,
        status: call.status,
        startedAt: call.startedAt,
        ringSeconds: Math.max(0, Math.ceil((call.expiresAt.getTime() - Date.now()) / 1000)),
        answeredAt: call.answeredAt,
        endedAt: call.endedAt,
      },
    });
  }),
);
