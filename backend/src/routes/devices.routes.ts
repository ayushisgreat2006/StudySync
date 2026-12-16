import { Router } from 'express';
import { z } from 'zod';
import { Device } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';
import { emitToUser } from '../realtime/hub';

export const devicesRouter = Router();

devicesRouter.get(
  '/',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const devices = await Device.find({ userId, revoked: false }).sort({ lastActiveAt: -1 }).lean();
    res.json({
      devices: devices.map((d) => ({
        deviceId: d.deviceId,
        name: d.name,
        platform: d.platform,
        appVersion: d.appVersion,
        lastActiveAt: d.lastActiveAt,
        current: d.deviceId === deviceId,
        hasPush: Boolean(d.fcmToken),
      })),
    });
  }),
);

const pushSchema = z.object({
  deviceId: z.string().min(4).max(120),
  fcmToken: z.string().max(4096),
});

devicesRouter.post(
  '/push-token',
  requireAuth,
  validate(pushSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const body = req.body as z.infer<typeof pushSchema>;
    if (body.deviceId !== auth(req).deviceId) throw new AppError(403, 'Token must belong to the current device');
    const result = await Device.updateOne(
      { userId, deviceId: body.deviceId, revoked: false },
      { $set: { fcmToken: body.fcmToken, lastActiveAt: new Date() } },
    );
    if (result.matchedCount === 0) throw new AppError(404, 'Unknown device');
    res.json({ ok: true });
  }),
);

const revokeSchema = z.object({ deviceId: z.string().min(4).max(120) });

/** Remote logout: the target device is kicked off sockets and cannot refresh. */
devicesRouter.post(
  '/revoke',
  requireAuth,
  validate(revokeSchema),
  asyncHandler(async (req, res) => {
    const { userId, deviceId } = auth(req);
    const body = req.body as z.infer<typeof revokeSchema>;
    const target = await Device.findOne({ userId, deviceId: body.deviceId });
    if (!target) throw new AppError(404, 'Device not found');
    target.revoked = true;
    target.refreshTokenHash = null;
    target.fcmToken = null;
    await target.save();
    emitToUser(userId, 'device:revoked', { deviceId: body.deviceId, by: deviceId });
    res.json({ ok: true });
  }),
);
