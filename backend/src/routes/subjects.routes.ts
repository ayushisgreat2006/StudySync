import { Router } from 'express';
import { z } from 'zod';
import { Types } from 'mongoose';
import { Subject, Topic } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { emitToUser } from '../realtime/hub';

export const subjectsRouter = Router();

const subjectSchema = z.object({
  name: z.string().min(1).max(60),
  color: z.string().regex(/^#[0-9a-fA-F]{6}$/).default('#FFFFFF'),
  icon: z.string().max(40).default('book'),
  order: z.number().int().min(0).max(9999).default(0),
});

subjectsRouter.get(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const rows = await Subject.find({ userId, archived: false }).sort({ order: 1, createdAt: 1 }).lean();
    res.json({
      subjects: rows.map((s) => ({
        id: String(s._id),
        name: s.name,
        color: s.color,
        icon: s.icon,
        order: s.order,
      })),
    });
  }),
);

subjectsRouter.post(
  '/',
  requireAuth,
  validate(subjectSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof subjectSchema>;
    const count = await Subject.countDocuments({ userId, archived: false });
    if (count >= 30) throw new AppError(400, 'Subject limit reached (30)');
    const doc = await Subject.create({ ...body, userId });
    emitToUser(userId, 'subject:changed', { action: 'created', subjectId: String(doc._id) });
    res.status(201).json({ subject: { id: String(doc._id), ...body } });
  }),
);

subjectsRouter.patch(
  '/:id',
  requireAuth,
  validate(subjectSchema.partial()),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof subjectSchema>;
    if (!Types.ObjectId.isValid(req.params.id)) throw new AppError(400, 'Bad subject id');
    const doc = await Subject.findOneAndUpdate(
      { _id: req.params.id, userId },
      { $set: body },
      { new: true },
    ).lean();
    if (!doc) throw new AppError(404, 'Subject not found');
    emitToUser(userId, 'subject:changed', { action: 'updated', subjectId: String(doc._id) });
    res.json({ subject: { id: String(doc._id), name: doc.name, color: doc.color, icon: doc.icon, order: doc.order } });
  }),
);

subjectsRouter.delete(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Subject.findOneAndUpdate(
      { _id: req.params.id, userId },
      { $set: { archived: true } },
      { new: true },
    );
    if (!doc) throw new AppError(404, 'Subject not found');
    await Topic.updateMany({ userId, subjectId: doc._id }, { $set: { order: 0 } });
    emitToUser(userId, 'subject:changed', { action: 'deleted', subjectId: String(doc._id) });
    res.json({ ok: true });
  }),
);

// ---------- Topics / subtopics ----------

export const topicsRouter = Router();

const topicSchema = z.object({
  subjectId: z.string().min(1),
  name: z.string().min(1).max(140),
  parentId: z.string().nullable().optional(),
  order: z.number().int().min(0).max(9999).default(0),
});

topicsRouter.get(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const filter: Record<string, unknown> = { userId };
    if (typeof req.query.subjectId === 'string' && Types.ObjectId.isValid(req.query.subjectId)) {
      filter.subjectId = req.query.subjectId;
    }
    const rows = await Topic.find(filter).sort({ order: 1, createdAt: 1 }).lean();
    res.json({
      topics: rows.map((t) => ({
        id: String(t._id),
        subjectId: String(t.subjectId),
        parentId: t.parentId ? String(t.parentId) : null,
        name: t.name,
        done: t.done,
        order: t.order,
      })),
    });
  }),
);

topicsRouter.post(
  '/',
  requireAuth,
  validate(topicSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof topicSchema>;
    const subject = await Subject.findOne({ _id: body.subjectId, userId }).lean();
    if (!subject) throw new AppError(404, 'Subject not found');
    if (body.parentId) {
      const parent = await Topic.findOne({ _id: body.parentId, userId, subjectId: body.subjectId }).lean();
      if (!parent) throw new AppError(404, 'Parent topic not found');
    }
    const doc = await Topic.create({
      userId,
      subjectId: body.subjectId,
      parentId: body.parentId ?? null,
      name: body.name,
      order: body.order,
    });
    emitToUser(userId, 'subject:changed', { action: 'topic:created', subjectId: body.subjectId });
    res.status(201).json({
      topic: {
        id: String(doc._id),
        subjectId: body.subjectId,
        parentId: body.parentId ?? null,
        name: doc.name,
        done: false,
        order: doc.order,
      },
    });
  }),
);

const topicPatch = z.object({
  name: z.string().min(1).max(140).optional(),
  done: z.boolean().optional(),
  order: z.number().int().min(0).max(9999).optional(),
});

topicsRouter.patch(
  '/:id',
  requireAuth,
  validate(topicPatch),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Topic.findOneAndUpdate({ _id: req.params.id, userId }, { $set: req.body }, { new: true }).lean();
    if (!doc) throw new AppError(404, 'Topic not found');
    emitToUser(userId, 'subject:changed', { action: 'topic:updated', subjectId: String(doc.subjectId) });
    res.json({ ok: true, topic: { id: String(doc._id), done: doc.done, name: doc.name, order: doc.order } });
  }),
);

topicsRouter.delete(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Topic.findOneAndDelete({ _id: req.params.id, userId }).lean();
    if (!doc) throw new AppError(404, 'Topic not found');
    await Topic.deleteMany({ userId, parentId: doc._id });
    emitToUser(userId, 'subject:changed', { action: 'topic:deleted', subjectId: String(doc.subjectId) });
    res.json({ ok: true });
  }),
);
