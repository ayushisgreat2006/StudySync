import { Router } from 'express';
import { z } from 'zod';
import { Subject, Timer, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { getActiveTimer, pauseTimerDoc, resumeTimerDoc, startTimer, stopTimer, timerView } from '../services/timer';
import { emitToUser } from '../realtime/hub';
import { localDateKey } from '../utils/dateKey';

export const timerRouter = Router();

const startSchema = z.object({
  mode: z.enum(['stopwatch', 'countdown', 'pomodoro']).default('stopwatch'),
  subjectId: z.string().nullable().optional(),
  targetMinutes: z.number().int().min(0).max(1440).default(0),
  focusMinutes: z.number().int().min(1).max(240).default(25),
  breakMinutes: z.number().int().min(1).max(60).default(5),
  rounds: z.number().int().min(1).max(12).default(4),
});

async function tzOf(userId: string): Promise<string> {
  const user = await User.findById(userId).select('timezone').lean();
  return user?.timezone ?? 'UTC';
}

timerRouter.get(
  '/active',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const now = Date.now();
    const doc = await getActiveTimer(userId);
    const tz = await tzOf(userId);
    res.json({ timer: doc ? timerView(doc, now, tz) : null, serverNow: now });
  }),
);

timerRouter.post(
  '/start',
  requireAuth,
  validate(startSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof startSchema>;
    if (body.subjectId) {
      const subject = await Subject.findOne({ _id: body.subjectId, userId }).lean();
      if (!subject) throw new AppError(404, 'Subject not found');
    }
    const now = Date.now();
    const doc = await startTimer(userId, {
      mode: body.mode,
      subjectId: body.subjectId ?? null,
      targetMinutes: body.targetMinutes,
      focusMinutes: body.focusMinutes,
      breakMinutes: body.breakMinutes,
      rounds: body.rounds,
    }, now);
    const tz = await tzOf(userId);
    res.status(201).json({ timer: timerView(doc, now, tz), serverNow: now });
  }),
);

timerRouter.post(
  '/pause',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const now = Date.now();
    const doc = await pauseTimerDoc(userId, now);
    res.json({ timer: timerView(doc, now, await tzOf(userId)), serverNow: now });
  }),
);

timerRouter.post(
  '/resume',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const now = Date.now();
    const doc = await resumeTimerDoc(userId, now);
    res.json({ timer: timerView(doc, now, await tzOf(userId)), serverNow: now });
  }),
);

timerRouter.post(
  '/stop',
  requireAuth,
  validate(z.object({
    timerId: z.string().regex(/^[a-f0-9]{24}$/i),
    stoppedAtMs: z.number().int().positive(),
  }).or(z.object({}).strict()).default({})),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const now = Date.now();
    const result = await stopTimer(userId, Math.min(req.body.stoppedAtMs ?? now, now), 'server', req.body.timerId);
    res.json({ ok: true, result, serverNow: now });
  }),
);

/**
 * Offline replay. The client sends its own start/stop pair with client
 * timestamps and a stable clientId. Last write wins; duplicates are ignored.
 */
const syncSchema = z.object({
  clientId: z.string().min(6).max(120),
  startedAtMs: z.number().int().positive(),
  endedAtMs: z.number().int().positive(),
  mode: z.enum(['stopwatch', 'countdown', 'pomodoro']).default('stopwatch'),
  subjectId: z.string().nullable().optional(),
});

timerRouter.post(
  '/sync',
  requireAuth,
  validate(syncSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof syncSchema>;
    const now = Date.now();
    if (body.endedAtMs <= body.startedAtMs) throw new AppError(400, 'endedAtMs must be after startedAtMs');
    if (body.endedAtMs > now + 5 * 60 * 1000) throw new AppError(400, 'Future timestamps are rejected');
    const capMs = 24 * 60 * 60 * 1000;
    const totalMs = Math.min(body.endedAtMs - body.startedAtMs, capMs);
    const startMs = body.endedAtMs - totalMs;

    const tz = await tzOf(userId);
    const { splitByLocalDay } = await import('../utils/time');
    const { Session } = await import('../models');
    const slices = splitByLocalDay(startMs, body.endedAtMs, tz);
    let inserted = 0;
    for (const s of slices) {
      try {
        await Session.create({
          userId,
          subjectId: body.subjectId ?? null,
          dateKey: s.dateKey,
          startedAt: new Date(s.startMs),
          endedAt: new Date(s.endMs),
          seconds: s.seconds,
          mode: body.mode,
          source: 'client-sync',
          clientId: `${body.clientId}:${s.dateKey}`,
        });
        inserted += 1;
      } catch (err) {
        if ((err as { code?: number }).code !== 11000) throw err;
      }
    }
    emitToUser(userId, 'stats:updated', { at: now, source: 'sync' });
    res.json({ ok: true, inserted, slices: slices.map((s) => ({ dateKey: s.dateKey, seconds: s.seconds })), serverNow: now });
  }),
);

timerRouter.delete(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Timer.findOne({ _id: req.params.id, userId, active: true });
    if (!doc) throw new AppError(404, 'Active timer not found');
    doc.active = false;
    doc.status = 'stopped';
    doc.startedAt = null;
    doc.pausedAt = null;
    await doc.save();
    emitToUser(userId, 'timer:stopped', { discarded: true, serverNow: Date.now() });
    res.json({ ok: true, localDate: localDateKey(Date.now(), await tzOf(userId)) });
  }),
);
