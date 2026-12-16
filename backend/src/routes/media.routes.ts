import { Router } from 'express';
import { z } from 'zod';
import crypto from 'crypto';
import { Types } from 'mongoose';
import cloudinary from 'cloudinary';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { env } from '../config/env';
import { getConversationForUser } from '../services/chat';
import { assertChatUnlocked } from '../services/streak';

export const mediaRouter = Router();

const signSchema = z.object({
  resourceType: z.enum(['raw']).default('raw'),
  publicId: z.string().min(6).max(120).optional(),
});

/**
 * Signed direct-upload payload. The file the client uploads is already
 * AES-256-GCM ciphertext. Keys and IVs never reach this endpoint.
 */
mediaRouter.post(
  '/sign',
  requireAuth,
  validate(signSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    if (!env.mediaEnabled) throw new AppError(503, 'Media is disabled on this server');

    // Pair check: only paired users may upload.
    await assertChatUnlocked(new Types.ObjectId(userId));
    const { pair } = await getConversationForUser(userId);

    const timestamp = Math.floor(Date.now() / 1000);
    const publicId = `ss_${crypto.randomUUID()}`;
    const folder = `studysync/${String(pair._id)}`;
    const params: Record<string, string | number> = {
      folder,
      public_id: publicId,
      timestamp,
    };
    const toSign = Object.keys(params)
      .sort()
      .map((k) => `${k}=${params[k]}`)
      .join('&');
    const signature = crypto
      .createHash('sha1')
      .update(`${toSign}${env.cloudinaryApiSecret}`)
      .digest('hex');

    res.json({
      cloudName: env.cloudinaryCloudName,
      apiKey: env.cloudinaryApiKey,
      timestamp,
      signature,
      folder,
      publicId,
      resourceType: 'raw',
      uploadUrl: `https://api.cloudinary.com/v1_1/${env.cloudinaryCloudName}/raw/upload`,
      maxBytes: 10 * 1024 * 1024,
    });
  }),
);

const destroySchema = z.object({ publicId: z.string().min(1).max(200) });

/** Delete for everyone: destroy the raw blob. Idempotent. */
mediaRouter.post(
  '/destroy',
  requireAuth,
  validate(destroySchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    if (!env.mediaEnabled) throw new AppError(503, 'Media is disabled on this server');
    const body = req.body as z.infer<typeof destroySchema>;
    const { pair } = await getConversationForUser(userId);
    if (!body.publicId.startsWith(`studysync/${String(pair._id)}/`)) {
      throw new AppError(403, 'Not a file of your conversation');
    }
    cloudinary.v2.config({
      cloud_name: env.cloudinaryCloudName,
      api_key: env.cloudinaryApiKey,
      api_secret: env.cloudinaryApiSecret,
      secure: true,
    });
    try {
      await cloudinary.v2.uploader.destroy(body.publicId, { resource_type: 'raw', invalidate: true });
    } catch {
      // Already gone is fine.
    }
    res.json({ ok: true });
  }),
);

/** Server-side upload for ciphertext blobs is NOT offered: no disk, no buffer. */
mediaRouter.get(
  '/status',
  requireAuth,
  asyncHandler(async (_req, res) => {
    res.json({ enabled: env.mediaEnabled, directUpload: true });
  }),
);
