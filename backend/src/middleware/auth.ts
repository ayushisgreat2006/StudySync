import type { NextFunction, Request, Response } from 'express';
import { Device } from '../models';
import { AppError } from '../services/errors';
import { verifyAccessToken } from '../services/tokens';

export interface AuthContext {
  userId: string;
  deviceId: string;
}

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      auth?: AuthContext;
    }
  }
}

export async function requireAuth(req: Request, _res: Response, next: NextFunction): Promise<void> {
  try {
    const header = req.headers.authorization ?? '';
    const [scheme, token] = header.split(' ');
    if (scheme !== 'Bearer' || !token) throw new AppError(401, 'Missing bearer token');
    const payload = verifyAccessToken(token);
    const device = await Device.findOne({ userId: payload.sub, deviceId: payload.deviceId }).lean();
    if (!device || device.revoked) throw new AppError(401, 'Device session revoked');
    req.auth = { userId: payload.sub, deviceId: payload.deviceId };
    next();
  } catch (err) {
    if (err instanceof AppError) return next(err);
    next(new AppError(401, 'Invalid or expired token'));
  }
}

export function auth(req: Request): AuthContext {
  if (!req.auth) throw new AppError(401, 'Not authenticated');
  return req.auth;
}
