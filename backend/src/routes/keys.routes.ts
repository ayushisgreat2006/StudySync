import { Router } from 'express';
import { z } from 'zod';
import { Types } from 'mongoose';
import { Device, KeyBundle, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { emitToUser } from '../realtime/hub';

export const keysRouter = Router();

const bundleSchema = z.object({
  deviceId: z.string().min(1).max(120),
  registrationId: z.number().int().min(0),
  identityKey: z.string().min(10).max(4096),
  signedPreKey: z.object({
    keyId: z.number().int().min(0),
    publicKey: z.string().min(10).max(4096),
    signature: z.string().min(10).max(4096),
  }),
  oneTimePreKeys: z
    .array(z.object({ keyId: z.number().int().min(0), publicKey: z.string().min(10).max(4096) }))
    .max(200)
    .default([]),
});

/** Upload or replace this device's key bundle. Private keys never leave the phone. */
keysRouter.post(
  '/bundle',
  requireAuth,
  validate(bundleSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof bundleSchema>;
    if (body.deviceId !== req.auth?.deviceId) throw new AppError(403, 'Bundle deviceId must match this device');
    await KeyBundle.findOneAndUpdate(
      { userId, deviceId: body.deviceId },
      {
        $set: {
          registrationId: body.registrationId,
          identityKey: body.identityKey,
          signedPreKey: body.signedPreKey,
          oneTimePreKeys: body.oneTimePreKeys,
          updatedAt: new Date(),
        },
      },
      { upsert: true },
    );
    res.json({ ok: true });
  }),
);

/** Fetch the partner's bundles (one per device) so we can fan out envelopes. */
keysRouter.get(
  '/bundles/:userId',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const targetId = req.params.userId;
    if (!Types.ObjectId.isValid(targetId)) throw new AppError(400, 'Bad user id');
    const devices = await Device.find({ userId: targetId, revoked: false }).select('deviceId name').lean();
    const bundles = await KeyBundle.find({ userId: targetId, deviceId: { $in: devices.map((d) => d.deviceId) } }).lean();
    res.json({
      userId: targetId,
      devices: bundles.map((b) => ({
        deviceId: b.deviceId,
        registrationId: b.registrationId,
        identityKey: b.identityKey,
        signedPreKey: b.signedPreKey,
        oneTimePreKey: b.oneTimePreKeys[0] ?? null,
        preKeyCount: b.oneTimePreKeys.length,
      })),
    });
  }),
);

/** Low pre-key warning so the client can top up. */
keysRouter.get(
  '/count',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const bundle = await KeyBundle.findOne({ userId, deviceId }).lean();
    res.json({ count: bundle?.oneTimePreKeys.length ?? 0 });
  }),
);
