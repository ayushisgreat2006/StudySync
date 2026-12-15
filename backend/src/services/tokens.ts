import jwt from 'jsonwebtoken';
import crypto from 'crypto';
import { Types } from 'mongoose';
import { env, ACCESS_TOKEN_TTL } from '../config/env';

export interface AccessTokenPayload {
  sub: string;
  deviceId: string;
  jti: string;
}

export function signAccessToken(userId: string, deviceId: string): string {
  const jti = crypto.randomUUID();
  return jwt.sign({ sub: userId, deviceId, jti }, env.jwtSecret, {
    expiresIn: ACCESS_TOKEN_TTL,
    issuer: 'studysync',
  });
}

export function verifyAccessToken(token: string): AccessTokenPayload {
  const decoded = jwt.verify(token, env.jwtSecret, { issuer: 'studysync' }) as jwt.JwtPayload;
  if (!decoded.sub || !decoded.deviceId) throw new Error('Invalid token payload');
  return { sub: String(decoded.sub), deviceId: String(decoded.deviceId), jti: String(decoded.jti ?? '') };
}

export function signRefreshToken(userId: string, deviceId: string): string {
  return jwt.sign({ sub: userId, deviceId, typ: 'refresh' }, env.jwtRefreshSecret, {
    expiresIn: `${30 * 24}h`,
    issuer: 'studysync',
  });
}

export function verifyRefreshToken(token: string): { sub: string; deviceId: string } {
  const decoded = jwt.verify(token, env.jwtRefreshSecret, { issuer: 'studysync' }) as jwt.JwtPayload;
  if (decoded.typ !== 'refresh') throw new Error('Not a refresh token');
  return { sub: String(decoded.sub), deviceId: String(decoded.deviceId) };
}

export function hashToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

export function isObjectIdString(value: string): boolean {
  return Types.ObjectId.isValid(value) && String(new Types.ObjectId(value)) === value;
}
