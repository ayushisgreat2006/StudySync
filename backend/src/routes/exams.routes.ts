import { Router } from 'express';
import { z } from 'zod';
import { Exam, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { emitToUser } from '../realtime/hub';
import { daysBetweenKeys, localDateKey } from '../utils/dateKey';

export const examsRouter = Router();

const createSchema = z.object({
  title: z.string().min(1).max(200),
  dateKey: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  subjectId: z.string().nullable().optional(),
  notes: z.string().max(2000).default(''),
});

examsRouter.get(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const user = await User.findById(userId).select('timezone').lean();
    const today = localDateKey(Date.now(), user?.timezone ?? 'UTC');
    const rows = await Exam.find({ userId, dateKey: { $gte: today } }).sort({ dateKey: 1 }).limit(100).lean();
    res.json({
      today,
      exams: rows.map((e) => ({
        id: String(e._id),
        title: e.title,
        dateKey: e.dateKey,
        subjectId: e.subjectId ? String(e.subjectId) : null,
        notes: e.notes,
        daysLeft: daysBetweenKeys(today, e.dateKey),
      })),
    });
  }),
);

examsRouter.post(
  '/',
  requireAuth,
  validate(createSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof createSchema>;
    const examDate = new Date(`${body.dateKey}T00:00:00.000Z`);
    const doc = await Exam.create({
      userId,
      title: body.title,
      dateKey: body.dateKey,
      examDate,
      subjectId: body.subjectId ?? null,
      notes: body.notes,
    });
    emitToUser(userId, 'exam:changed', { action: 'created', examId: String(doc._id) });
    res.status(201).json({ exam: { id: String(doc._id), title: doc.title, dateKey: doc.dateKey } });
  }),
);

const patchSchema = z.object({
  title: z.string().min(1).max(200).optional(),
  dateKey: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  notes: z.string().max(2000).optional(),
  subjectId: z.string().nullable().optional(),
});

examsRouter.patch(
  '/:id',
  requireAuth,
  validate(patchSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof patchSchema>;
    const patch: Record<string, unknown> = { ...body };
    if (body.dateKey) patch.examDate = new Date(`${body.dateKey}T00:00:00.000Z`);
    const doc = await Exam.findOneAndUpdate({ _id: req.params.id, userId }, { $set: patch }, { new: true }).lean();
    if (!doc) throw new AppError(404, 'Exam not found');
    emitToUser(userId, 'exam:changed', { action: 'updated', examId: String(doc._id) });
    res.json({ ok: true });
  }),
);

examsRouter.delete(
  '/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const doc = await Exam.findOneAndDelete({ _id: req.params.id, userId }).lean();
    if (!doc) throw new AppError(404, 'Exam not found');
    emitToUser(userId, 'exam:changed', { action: 'deleted', examId: String(doc._id) });
    res.json({ ok: true });
  }),
);
