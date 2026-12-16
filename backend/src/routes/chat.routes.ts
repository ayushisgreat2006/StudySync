import { Router } from 'express';
import { z } from 'zod';
import rateLimit from 'express-rate-limit';
import { Message } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { chatLockState } from '../services/streak';
import {
  deleteForEveryone,
  editMessage,
  getConversationForUser,
  listMessages,
  markDelivered,
  markRead,
  reactToMessage,
  sendMessage,
  setPinned,
} from '../services/chat';
import { Types } from 'mongoose';

export const chatRouter = Router();

const sendLimiter = rateLimit({ windowMs: 60_000, limit: 120, standardHeaders: 'draft-7', legacyHeaders: false });

const envelopeSchema = z.object({
  deviceId: z.string().min(1).max(120),
  ciphertext: z.string().min(1).max(200_000),
  iv: z.string().max(200),
  messageType: z.number().int().min(0).max(20),
});

const sendSchema = z.object({
  clientId: z.string().min(6).max(120),
  kind: z.enum(['text', 'media', 'poll', 'view-once', 'sticker']).default('text'),
  envelopes: z.array(envelopeSchema).min(1).max(50),
  meta: z.record(z.unknown()).optional(),
  replyToId: z.string().nullable().optional(),
  ttlSeconds: z.number().int().min(5).max(7 * 24 * 3600).nullable().optional(),
});

chatRouter.get(
  '/lock',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    res.json(await chatLockState(new Types.ObjectId(userId)));
  }),
);

chatRouter.get(
  '/messages',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const result = await listMessages(userId, deviceId, {
      after: typeof req.query.after === 'string' ? req.query.after : undefined,
      before: typeof req.query.before === 'string' ? req.query.before : undefined,
      limit: Number(req.query.limit ?? 40),
      query: typeof req.query.q === 'string' ? req.query.q : undefined,
    });
    res.json(result);
  }),
);

chatRouter.post(
  '/messages',
  requireAuth,
  sendLimiter,
  validate(sendSchema),
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const body = req.body as z.infer<typeof sendSchema>;
    const result = await sendMessage(userId, deviceId, {
      clientId: body.clientId,
      kind: body.kind,
      envelopes: body.envelopes,
      meta: body.meta,
      replyToId: body.replyToId ?? null,
      ttlSeconds: body.ttlSeconds ?? null,
    });
    res.status(201).json({ message: result.message, conversationId: result.conversationId });
  }),
);

const editSchema = z.object({ envelopes: z.array(envelopeSchema).min(1).max(50) });

chatRouter.patch(
  '/messages/:id',
  requireAuth,
  validate(editSchema),
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const body = req.body as z.infer<typeof editSchema>;
    await editMessage(userId, deviceId, req.params.id, body.envelopes);
    res.json({ ok: true });
  }),
);

chatRouter.delete(
  '/messages/:id',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    await deleteForEveryone(userId, req.params.id);
    res.json({ ok: true, forEveryone: true });
  }),
);

const reactionSchema = z.object({ emoji: z.string().min(1).max(16) });

chatRouter.post(
  '/messages/:id/reaction',
  requireAuth,
  validate(reactionSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof reactionSchema>;
    await reactToMessage(userId, req.params.id, body.emoji);
    res.json({ ok: true });
  }),
);

const readSchema = z.object({ messageIds: z.array(z.string().min(1)).max(200) });

chatRouter.post(
  '/read',
  requireAuth,
  validate(readSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof readSchema>;
    const { conversation } = await getConversationForUser(userId);
    await markRead(userId, String(conversation._id), body.messageIds);
    res.json({ ok: true });
  }),
);

chatRouter.post(
  '/delivered',
  requireAuth,
  validate(readSchema),
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const body = req.body as z.infer<typeof readSchema>;
    await markDelivered(userId, deviceId, body.messageIds);
    res.json({ ok: true });
  }),
);

const pinSchema = z.object({ pinned: z.boolean() });

chatRouter.post(
  '/messages/:id/pin',
  requireAuth,
  validate(pinSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof pinSchema>;
    await setPinned(userId, req.params.id, body.pinned);
    res.json({ ok: true });
  }),
);

/** Pinned messages for the pin bar. Ciphertext only, as always. */
chatRouter.get(
  '/pinned',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const { conversation } = await getConversationForUser(userId);
    const rows = await Message.find({ conversationId: conversation._id, pinned: true, deletedAt: null })
      .sort({ _id: -1 })
      .limit(20);
    res.json({
      pinned: rows.map((m) => {
        const mine = m.envelopes.find((e) => String(e.userId) === userId && e.deviceId === deviceId);
        return {
          id: String(m._id),
          senderId: String(m.senderId),
          envelope: mine ? { ciphertext: mine.ciphertext, iv: mine.iv, messageType: mine.messageType } : null,
          clientId: m.clientId,
          createdAt: m.createdAt,
        };
      }),
    });
  }),
);

/** Client-side search index only: the server cannot read ciphertext. */
chatRouter.get(
  '/search',
  requireAuth,
  asyncHandler(async (req, res) => {
    const q = String(req.query.q ?? '').trim();
    if (!q) throw new AppError(400, 'Empty query');
    res.json({ supported: false, reason: 'Ciphertext is not searchable on the server. Search runs on the device store.' });
  }),
);
