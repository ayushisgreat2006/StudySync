import { Device } from '../models';
import { Types } from 'mongoose';
import { env } from '../config/env';

let initialized = false;
let messaging: import('firebase-admin/messaging').Messaging | null = null;

/**
 * FCM is optional. With no service account the whole layer is a no-op,
 * so the app and the server build and run without Firebase files.
 */
export async function initFcm(): Promise<boolean> {
  if (initialized) return messaging !== null;
  initialized = true;
  if (!env.fcmEnabled) {
    console.log('[fcm] disabled (FCM_SERVICE_ACCOUNT_JSON is empty)');
    return false;
  }
  try {
    const admin = await import('firebase-admin');
    const creds = JSON.parse(env.fcmServiceAccountJson) as Record<string, unknown>;
    if (!admin.apps.length) {
      admin.initializeApp({ credential: admin.credential.cert(creds as never) });
    }
    messaging = admin.messaging();
    console.log('[fcm] enabled');
    return true;
  } catch (err) {
    console.error('[fcm] init failed:', (err as Error).message);
    messaging = null;
    return false;
  }
}

export function fcmEnabled(): boolean {
  return messaging !== null;
}

async function tokensOfUser(userId: string, onlyDeviceIds?: string[]): Promise<string[]> {
  const filter: Record<string, unknown> = {
    userId: new Types.ObjectId(userId),
    revoked: false,
    fcmToken: { $ne: null },
  };
  if (onlyDeviceIds && onlyDeviceIds.length > 0) filter.deviceId = { $in: onlyDeviceIds };
  const devices = await Device.find(filter).select('fcmToken').lean();
  return devices.map((d) => d.fcmToken).filter((t): t is string => typeof t === 'string' && t.length > 0);
}

/**
 * High-priority DATA-ONLY push. The Android client builds the notification.
 * Used for alarm calls so the phone rings with the app closed.
 */
export async function sendAlarmCall(
  userId: string,
  payload: { callId: string; callerName: string; video: boolean; pairId: string },
): Promise<void> {
  if (!messaging) return;
  const tokens = await tokensOfUser(userId);
  if (tokens.length === 0) return;
  try {
    await messaging.sendEachForMulticast({
      tokens,
      data: {
        type: 'alarm_call',
        callId: payload.callId,
        callerName: payload.callerName,
        video: String(payload.video),
        pairId: payload.pairId,
      },
      android: { priority: 'high', ttl: 45000 },
    });
  } catch (err) {
    console.error('[fcm] alarm send failed:', (err as Error).message);
  }
}

/** Generic push. Never contains chat content, only a generic reminder. */
export async function sendGeneric(userId: string, title: string, body: string, data: Record<string, string> = {}): Promise<void> {
  if (!messaging) return;
  const tokens = await tokensOfUser(userId);
  if (tokens.length === 0) return;
  try {
    await messaging.sendEachForMulticast({
      tokens,
      notification: { title, body },
      data,
      android: { priority: 'normal' },
    });
  } catch (err) {
    console.error('[fcm] send failed:', (err as Error).message);
  }
}

/** Chat pushes are ALWAYS generic so a snooper learns nothing. */
export async function sendChatReminder(userId: string): Promise<void> {
  await sendGeneric(userId, 'Study reminder', 'You have an unread message in your study room.');
}

/** Clear stale ringing notifications when any device answers or ends the call. */
export async function stopAlarmCall(userId: string, callId: string): Promise<void> {
  if (!messaging) return;
  try {
    const tokens = await tokensOfUser(userId);
    if (tokens.length) await messaging.sendEachForMulticast({
      tokens, data: { type: 'alarm_stop', callId },
      android: { priority: 'high', ttl: 45000 },
    });
  } catch {
    // Notifications also expire locally.
  }
}
