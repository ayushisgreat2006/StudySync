import { Router } from 'express';
import argon2 from 'argon2';
import { z } from 'zod';
import rateLimit from 'express-rate-limit';
import { activePairOf } from '../services/streak';
import { Types } from 'mongoose';
import { Device, Pair, User } from '../models';
import { asyncHandler, validate } from '../middleware/validate';
import { auth, requireAuth } from '../middleware/auth';
import { AppError } from '../services/errors';
import { hashToken, signAccessToken, signRefreshToken, verifyRefreshToken } from '../services/tokens';
import { isValidTimezone } from '../utils/time';
import { emitToUser } from '../realtime/hub';

export const authRouter = Router();

const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 40,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
  message: { error: { code: 'rate_limited', message: 'Too many attempts. Try later.' } },
});

const deviceSchema = z.object({
  deviceId: z.string().min(4).max(120),
  name: z.string().max(80).default('Phone'),
  platform: z.string().max(30).default('android'),
  appVersion: z.string().max(30).default(''),
});

const registerSchema = z.object({
  email: z.string().email().max(160),
  username: z
    .string()
    .min(3)
    .max(24)
    .regex(/^[a-z0-9_]+$/, 'lowercase letters, numbers and underscore only'),
  displayName: z.string().min(1).max(40),
  password: z.string().min(8).max(200),
  timezone: z.string().max(60).default('UTC'),
  device: deviceSchema,
});

const loginSchema = z.object({
  email: z.string().email().max(160),
  password: z.string().min(1).max(200),
  device: deviceSchema,
});

const refreshSchema = z.object({
  refreshToken: z.string().min(20),
  device: deviceSchema,
});

async function issueTokens(userId: string, deviceId: string) {
  const accessToken = signAccessToken(userId, deviceId);
  const refreshToken = signRefreshToken(userId, deviceId);
  await Device.updateOne(
    { userId, deviceId },
    { $set: { refreshTokenHash: hashToken(refreshToken), lastActiveAt: new Date() } },
  );
  return { accessToken, refreshToken, expiresIn: 900 };
}

authRouter.post(
  '/register',
  authLimiter,
  validate(registerSchema),
  asyncHandler(async (req, res) => {
    const body = req.body as z.infer<typeof registerSchema>;
    const tz = isValidTimezone(body.timezone) ? body.timezone : 'UTC';
    const exists = await User.findOne({ $or: [{ email: body.email.toLowerCase() }, { username: body.username }] }).lean();
    if (exists) throw new AppError(409, 'Email or username already used');

    const passwordHash = await argon2.hash(body.password, { type: argon2.argon2id });
    const user = await User.create({
      email: body.email.toLowerCase(),
      username: body.username,
      displayName: body.displayName,
      passwordHash,
      timezone: tz,
    });

    await Device.findOneAndUpdate(
      { userId: user._id, deviceId: body.device.deviceId },
      {
        $set: {
          name: body.device.name,
          platform: body.device.platform,
          appVersion: body.device.appVersion,
          revoked: false,
          lastActiveAt: new Date(),
        },
      },
      { upsert: true },
    );

    const tokens = await issueTokens(String(user._id), body.device.deviceId);
    res.status(201).json({
      user: publicUser(user),
      device: { deviceId: body.device.deviceId },
      ...tokens,
    });
  }),
);

authRouter.post(
  '/login',
  authLimiter,
  validate(loginSchema),
  asyncHandler(async (req, res) => {
    const body = req.body as z.infer<typeof loginSchema>;
    const user = await User.findOne({ email: body.email.toLowerCase() }).select('+passwordHash');
    if (!user) throw new AppError(401, 'Wrong email or password');
    const ok = await argon2.verify(user.passwordHash, body.password);
    if (!ok) throw new AppError(401, 'Wrong email or password');

    await Device.findOneAndUpdate(
      { userId: user._id, deviceId: body.device.deviceId },
      {
        $set: {
          name: body.device.name,
          platform: body.device.platform,
          appVersion: body.device.appVersion,
          revoked: false,
          lastActiveAt: new Date(),
        },
      },
      { upsert: true },
    );
    user.lastSeenAt = new Date();
    await user.save();

    const tokens = await issueTokens(String(user._id), body.device.deviceId);
    emitToUser(String(user._id), 'device:changed', { deviceId: body.device.deviceId, action: 'login' });
    res.json({ user: publicUser(user), ...tokens });
  }),
);

authRouter.post(
  '/refresh',
  authLimiter,
  validate(refreshSchema),
  asyncHandler(async (req, res) => {
    const body = req.body as z.infer<typeof refreshSchema>;
    let payload: { sub: string; deviceId: string };
    try {
      payload = verifyRefreshToken(body.refreshToken);
    } catch {
      throw new AppError(401, 'Invalid refresh token');
    }
    const device = await Device.findOne({
      userId: payload.sub,
      deviceId: payload.deviceId,
      revoked: false,
    }).select('+refreshTokenHash');
    if (!device) throw new AppError(401, 'Device session revoked');
    if (device.refreshTokenHash !== hashToken(body.refreshToken)) {
      // Rotation reuse detected: kill this device.
      device.revoked = true;
      await device.save();
      throw new AppError(401, 'Refresh token reuse detected. Sign in again.');
    }
    const tokens = await issueTokens(payload.sub, payload.deviceId);
    res.json(tokens);
  }),
);

authRouter.post(
  '/logout',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    await Device.updateOne({ userId, deviceId }, { $set: { revoked: true, refreshTokenHash: null, fcmToken: null } });
    res.json({ ok: true });
  }),
);

authRouter.get(
  '/me',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const user = await User.findById(userId).lean();
    if (!user) throw new AppError(404, 'User not found');
    res.json({ user: publicUser(user), deviceId });
  }),
);

const updateMeSchema = z.object({
  displayName: z.string().trim().min(1).max(40).optional(),
  email: z.string().trim().email().max(160).toLowerCase().optional(),
  timezone: z.string().max(60).optional(),
  dailyGoalMinutes: z.number().int().min(10).max(1440).optional(),
  settings: z
    .object({
      theme: z.enum(['dark', 'light', 'system']).optional(),
      antiCheatSeconds: z.number().int().min(0).max(600).optional(),
      ambientSound: z.string().max(40).optional(),
      autoDnd: z.boolean().optional(),
      showPresence: z.boolean().optional(),
    })
    .optional(),
});

authRouter.patch(
  '/me',
  requireAuth,
  validate(updateMeSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof updateMeSchema>;
    const patch: Record<string, unknown> = {};
    if (body.email) patch.email = body.email;
    if (body.displayName) patch.displayName = body.displayName;
    if (body.timezone && isValidTimezone(body.timezone)) patch.timezone = body.timezone;
    if (body.dailyGoalMinutes !== undefined) patch.dailyGoalMinutes = body.dailyGoalMinutes;
    if (body.settings) {
      for (const [k, v] of Object.entries(body.settings)) {
        if (v !== undefined) patch[`settings.${k}`] = v;
      }
    }
    const user = await User.findByIdAndUpdate(userId, { $set: patch }, { new: true }).lean().catch((err: unknown) => {
      if ((err as { code?: number }).code === 11000) throw new AppError(409, 'Email already in use');
      throw err;
    });
    if (!user) throw new AppError(404, 'User not found');
    if (body.dailyGoalMinutes !== undefined) {
      const pair = await activePairOf(new Types.ObjectId(userId));
      if (pair) {
        const isA = String(pair.userAId) === userId;
        await Pair.updateOne({ _id: pair._id, status: 'active' }, { $set: {
          [isA ? 'minDailyMinutes' : 'minDailyMinutesB']: body.dailyGoalMinutes,
          pendingMinDailyMinutes: null, pendingMinuteChangeBy: null,
        } });
        emitToUser(String(isA ? pair.userBId : pair.userAId), 'pair:changed', { action: 'goal' });
        emitToUser(userId, 'pair:changed', { action: 'goal' });
      }
    }
    res.json({ user: publicUser(user) });
  }),
);

/** Chat password is separate from the login password. Salted hash, never returned. */
authRouter.get(
  '/chat-password/status',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const configured = await User.exists({ _id: userId, 'chatPassword.hash': { $ne: null } });
    res.set('Cache-Control', 'no-store').json({ configured: Boolean(configured) });
  }),
);

const chatPasswordSchema = z.object({
  password: z.string().min(4).max(64),
  decoyPassword: z.string().min(4).max(64).optional(),
});

authRouter.put(
  '/chat-password',
  requireAuth,
  validate(chatPasswordSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof chatPasswordSchema>;
    const patch: Record<string, string> = { 'chatPassword.hash': await argon2.hash(body.password) };
    if (body.decoyPassword) patch['chatPassword.decoyHash'] = await argon2.hash(body.decoyPassword);
    const saved = await User.updateOne({ _id: userId, 'chatPassword.hash': null }, { $set: patch });
    if (!saved.matchedCount) throw new AppError(409, 'Password already set. Enter it to continue.');
    res.json({ ok: true });
  }),
);

authRouter.patch(
  '/chat-password',
  requireAuth,
  authLimiter,
  validate(z.object({ current: z.string().min(1).max(64), password: z.string().min(4).max(64) })),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const user = await User.findById(userId).select('+chatPassword.hash +chatPassword.decoyHash');
    const previous = user?.chatPassword?.hash;
    if (!previous || !await argon2.verify(previous, req.body.current)) {
      throw new AppError(403, 'Incorrect current chat password');
    }
    if (user.chatPassword.decoyHash && await argon2.verify(user.chatPassword.decoyHash, req.body.password)) {
      throw new AppError(400, 'Choose a different password');
    }
    const saved = await User.updateOne({ _id: userId, 'chatPassword.hash': previous },
      { $set: { 'chatPassword.hash': await argon2.hash(req.body.password) } });
    if (!saved.matchedCount) throw new AppError(409, 'Password changed. Try again.');
    res.json({ ok: true });
  }),
);

const verifyChatPasswordSchema = z.object({ password: z.string().min(1).max(64) });

authRouter.post(
  '/chat-password/verify',
  requireAuth,
  validate(verifyChatPasswordSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof verifyChatPasswordSchema>;
    const user = await User.findById(userId).select('+chatPassword.hash +chatPassword.decoyHash');
    if (!user?.chatPassword?.hash) throw new AppError(400, 'Set a chat password first', undefined, 'chat_setup_required');
    if (await argon2.verify(user.chatPassword.hash, body.password)) {
      res.json({ ok: true, mode: 'real' });
      return;
    }
    if (user.chatPassword.decoyHash && (await argon2.verify(user.chatPassword.decoyHash, body.password))) {
      res.json({ ok: true, mode: 'decoy' });
      return;
    }
    // No hints on failure.
    throw new AppError(403, 'Wrong password', undefined, 'wrong_chat_password');
  }),
);

function publicUser(user: {
  _id: unknown;
  email: string;
  username: string;
  displayName: string;
  timezone: string;
  dailyGoalMinutes: number;
  streakFreezesPerMonth: number;
  settings?: unknown;
  isDummy?: boolean;
}) {
  return {
    id: String(user._id),
    email: user.email,
    username: user.username,
    displayName: user.displayName,
    timezone: user.timezone,
    dailyGoalMinutes: user.dailyGoalMinutes,
    streakFreezesPerMonth: user.streakFreezesPerMonth,
    settings: user.settings,
    isDummy: user.isDummy ?? false,
  };
}
