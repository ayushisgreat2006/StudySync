import { Router } from 'express';
import { z } from 'zod';
import { Types } from 'mongoose';
import { Task, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { emitToUser } from '../realtime/hub';
import { localDateKey, previousDateKeyString } from '../utils/dateKey';

export const tasksRouter = Router();

const createSchema = z.object({
  title: z.string().min(1).max(200),
  subjectId: z.string().nullable().optional(),
  dateKey: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
});

tasksRouter.get(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const user = await User.findById(userId).select('timezone').lean();
    const dateKey =
      typeof req.query.dateKey === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(req.query.dateKey)
        ? req.query.dateKey
        : localDateKey(Date.now(), user?.timezone ?? 'UTC');
    const rows = await Task.find({ userId, dateKey }).sort({ order: 1, createdAt: 1 }).lean();
    res.json({
      dateKey,
      tasks: rows.map((t) => ({
        id: String(t._id),
        title: t.title,
        done: t.done,
        order: t.order,
        subjectId: t.subjectId ? String(t.subjectId) : null,
        carriedFrom: t.carriedFrom,
      })),
    });
  }),
);

tasksRouter.post(
  '/',
  requireAuth,
  validate(createSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof createSchema>;
    const user = await User.findById(userId).select('timezone').lean();
    const dateKey = body.dateKey ?? localDateKey(Date.now(), user?.timezone ?? 'UTC');
    const last = await Task.findOne({ userId, dateKey }).sort({ order: -1 }).lean();
    const doc = await Task.create({
      userId,
      title: body.title,
      subjectId: body.subjectId ?? null,
      dateKey,
      order: (last?.order ?? -1) + 1,
    });
    emitToUser(userId, 'task:changed', { action: 'created', taskId: String(doc._id), dateKey });
    res.status(201).json({
      task: { id: String(doc._id), title: doc.title, done: false, order: doc.order, subjectId: body.subjectId ?? null },
    });
  }),
);

const patchSchema = z.object({
  title: z.string().min(1).max(200).optional(),
  done: z.boolean().optional(),
  subjectId: z.string().nullable().optional(),
});

tasksRouter.patch(
  '/:id',
  requireAuth,
  validate(patchSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Task.findOneAndUpdate({ _id: req.params.id, userId }, { $set: req.body }, { new: true }).lean();
    if (!doc) throw new AppError(404, 'Task not found');
    emitToUser(userId, 'task:changed', { action: 'updated', taskId: String(doc._id), dateKey: doc.dateKey });
    res.json({ ok: true });
  }),
);

tasksRouter.delete(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Task.findOneAndDelete({ _id: req.params.id, userId }).lean();
    if (!doc) throw new AppError(404, 'Task not found');
    emitToUser(userId, 'task:changed', { action: 'deleted', taskId: String(doc._id), dateKey: doc.dateKey });
    res.json({ ok: true });
  }),
);

const reorderSchema = z.object({
  dateKey: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  ids: z.array(z.string().min(1)).min(1).max(300),
});

tasksRouter.post(
  '/reorder',
  requireAuth,
  validate(reorderSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof reorderSchema>;
    const ids = body.ids.filter((id) => Types.ObjectId.isValid(id));
    const owned = await Task.find({ userId, _id: { $in: ids } }).select('_id').lean();
    const ownedSet = new Set(owned.map((o) => String(o._id)));
    const ops = ids
      .filter((id) => ownedSet.has(id))
      .map((id, index) => ({ updateOne: { filter: { _id: id, userId }, update: { $set: { order: index } } } }));
    if (ops.length > 0) await Task.bulkWrite(ops);
    emitToUser(userId, 'task:changed', { action: 'reordered', dateKey: body.dateKey });
    res.json({ ok: true });
  }),
);

/**
 * Carry over unfinished tasks from the previous day, once per day.
 * Idempotent: the same title is never duplicated for the target date.
 */
tasksRouter.post(
  '/carry-over',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const user = await User.findById(userId).select('timezone').lean();
    const today = localDateKey(Date.now(), user?.timezone ?? 'UTC');
    const yesterday = previousDateKeyString(today);
    const pending = await Task.find({ userId, dateKey: yesterday, done: false }).lean();
    let created = 0;
    for (const t of pending) {
      const dup = await Task.findOne({ userId, dateKey: today, title: t.title }).lean();
      if (dup) continue;
      await Task.create({
        userId,
        title: t.title,
        subjectId: t.subjectId ?? null,
        dateKey: today,
        order: t.order,
        carriedFrom: yesterday,
      });
      created += 1;
    }
    if (created > 0) emitToUser(userId, 'task:changed', { action: 'carried', dateKey: today });
    res.json({ ok: true, dateKey: today, created });
  }),
);
