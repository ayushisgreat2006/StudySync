import type { Server, Socket } from 'socket.io';
import { Types } from 'mongoose';
import { Call, Conversation, Device, Pair, User } from '../models';
import { verifyAccessToken } from '../services/tokens';
import { conversationRoom, pairRoom, serverNow, setIo, userRoom } from './hub';
import { getActiveTimer, pauseTimerDoc, resumeTimerDoc, startTimer, stopTimer, timerView } from '../services/timer';
import { chatLockState } from '../services/streak';
import { deleteForEveryone, editMessage, markDelivered, markRead, reactToMessage, sendMessage, setPinned, typing } from '../services/chat';
import { sendAlarmCall } from '../services/fcm';

interface SocketAuth {
  userId: string;
  deviceId: string;
}

interface AuthedSocket extends Socket {
  data: { auth?: SocketAuth };
}

function ack(cb: unknown): (payload: unknown) => void {
  return typeof cb === 'function' ? (cb as (p: unknown) => void) : () => undefined;
}

function fail(cb: unknown, message: string, code = 'error'): void {
  ack(cb)({ ok: false, error: { code, message } });
}

async function roomsOf(me: SocketAuth): Promise<string[]> {
  const rooms = [userRoom(me.userId), `device:${me.deviceId}`];
  const pair = await Pair.findOne({
    status: 'active',
    $or: [{ userAId: me.userId }, { userBId: me.userId }],
  }).lean();
  if (pair) {
    rooms.push(pairRoom(String(pair._id)));
    const conv = await Conversation.findOne({ pairId: pair._id }).lean();
    if (conv) rooms.push(conversationRoom(String(conv._id)));
  }
  return rooms;
}

export function registerSockets(io: Server): void {
  setIo(io);

  io.use(async (socket, next) => {
    try {
      const raw = socket.handshake.auth as { token?: string; deviceId?: string };
      if (!raw?.token || !raw?.deviceId) throw new Error('Missing handshake auth');
      const payload = verifyAccessToken(raw.token);
      if (payload.deviceId !== raw.deviceId) throw new Error('Device mismatch');
      const device = await Device.findOne({ userId: payload.sub, deviceId: raw.deviceId }).lean();
      if (!device || device.revoked) throw new Error('Device revoked');
      (socket as AuthedSocket).data.auth = { userId: payload.sub, deviceId: raw.deviceId };
      next();
    } catch (err) {
      next(new Error((err as Error).message || 'Unauthorized'));
    }
  });

  io.on('connection', async (socket: AuthedSocket) => {
    const auth = socket.data.auth as SocketAuth;
    const rooms = await roomsOf(auth);
    for (const room of rooms) socket.join(room);
    socket.emit('hello', { userId: auth.userId, deviceId: auth.deviceId, serverNow: serverNow() });

    deviceTouch(auth.userId, auth.deviceId).catch(() => undefined);
    socket.to(pairRoom(rooms.find((r) => r.startsWith('pair:'))?.slice(5) ?? 'none')).emit('presence:updated', {
      userId: auth.userId,
      online: true,
    });

    // ---------- timer ----------
    socket.on('timer:sync', async (cb) => {
      const doc = await getActiveTimer(auth.userId);
      const user = await User.findById(auth.userId).select('timezone').lean();
      const now = Date.now();
      ack(cb)({
        ok: true,
        serverNow: now,
        timer: doc ? timerView(doc, now, user?.timezone ?? 'UTC') : null,
      });
    });

    socket.on('timer:start', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as {
          mode?: 'stopwatch' | 'countdown' | 'pomodoro';
          subjectId?: string | null;
          targetMinutes?: number;
          focusMinutes?: number;
          breakMinutes?: number;
          rounds?: number;
        };
        const now = Date.now();
        const doc = await startTimer(auth.userId, {
          mode: p.mode ?? 'stopwatch',
          subjectId: p.subjectId ?? null,
          targetMinutes: p.targetMinutes ?? 0,
          focusMinutes: p.focusMinutes ?? 25,
          breakMinutes: p.breakMinutes ?? 5,
          rounds: p.rounds ?? 4,
        }, now);
        const user = await User.findById(auth.userId).select('timezone').lean();
        ack(cb)({ ok: true, timer: timerView(doc, now, user?.timezone ?? 'UTC'), serverNow: now });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('timer:pause', async (_p, cb) => {
      try {
        const doc = await pauseTimerDoc(auth.userId, Date.now());
        const user = await User.findById(auth.userId).select('timezone').lean();
        ack(cb)({ ok: true, timer: timerView(doc, Date.now(), user?.timezone ?? 'UTC'), serverNow: Date.now() });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('timer:resume', async (_p, cb) => {
      try {
        const doc = await resumeTimerDoc(auth.userId, Date.now());
        const user = await User.findById(auth.userId).select('timezone').lean();
        ack(cb)({ ok: true, timer: timerView(doc, Date.now(), user?.timezone ?? 'UTC'), serverNow: Date.now() });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('timer:stop', async (_p, cb) => {
      try {
        const result = await stopTimer(auth.userId, Date.now(), 'server');
        ack(cb)({ ok: true, result, serverNow: Date.now() });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    // ---------- presence ----------
    socket.on('presence:update', async (payload) => {
      const p = (payload ?? {}) as { showPresence?: boolean };
      if (typeof p.showPresence === 'boolean') {
        await User.updateOne({ _id: auth.userId }, { $set: { 'settings.showPresence': p.showPresence } });
      }
      const pair = await Pair.findOne({ status: 'active', $or: [{ userAId: auth.userId }, { userBId: auth.userId }] }).lean();
      if (pair) {
        io.to(pairRoom(String(pair._id))).emit('presence:updated', {
          userId: auth.userId,
          online: Boolean(p.showPresence),
          at: Date.now(),
        });
      }
    });

    // ---------- chat ----------
    socket.on('chat:join', async (cb) => {
      const fresh = await roomsOf(auth);
      for (const room of fresh) socket.join(room);
      const lock = await chatLockState(new Types.ObjectId(auth.userId));
      ack(cb)({ ok: true, rooms: fresh, lock });
    });

    socket.on('chat:typing', async (payload) => {
      const p = (payload ?? {}) as { conversationId?: string; isTyping?: boolean };
      if (!p.conversationId) return;
      await typing(auth.userId, p.conversationId, Boolean(p.isTyping)).catch(() => undefined);
    });

    socket.on('chat:send', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as {
          clientId: string;
          kind?: 'text' | 'media' | 'poll' | 'view-once' | 'sticker';
          envelopes: { deviceId: string; ciphertext: string; iv: string; messageType: number }[];
          meta?: Record<string, unknown>;
          replyToId?: string | null;
          ttlSeconds?: number | null;
        };
        if (!p?.clientId || !Array.isArray(p.envelopes)) return fail(cb, 'Bad payload', 'bad_request');
        const result = await sendMessage(auth.userId, auth.deviceId, {
          clientId: p.clientId,
          kind: p.kind ?? 'text',
          envelopes: p.envelopes,
          meta: p.meta,
          replyToId: p.replyToId ?? null,
          ttlSeconds: p.ttlSeconds ?? null,
        });
        ack(cb)({ ok: true, message: result.message });
      } catch (err) {
        const e = err as { status?: number; message: string; details?: unknown };
        ack(cb)({ ok: false, error: { code: e.status === 423 ? 'chat_locked' : 'error', message: e.message, details: e.details } });
      }
    });

    socket.on('chat:edit', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as { messageId: string; envelopes: { deviceId: string; ciphertext: string; iv: string; messageType: number }[] };
        await editMessage(auth.userId, auth.deviceId, p.messageId, p.envelopes);
        ack(cb)({ ok: true });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('chat:delete', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as { messageId: string };
        await deleteForEveryone(auth.userId, p.messageId);
        ack(cb)({ ok: true });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('chat:reaction', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as { messageId: string; emoji: string };
        await reactToMessage(auth.userId, p.messageId, p.emoji);
        ack(cb)({ ok: true });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('chat:pin', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as { messageId: string; pinned: boolean };
        await setPinned(auth.userId, p.messageId, Boolean(p.pinned));
        ack(cb)({ ok: true });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('chat:read', async (payload) => {
      const p = (payload ?? {}) as { conversationId: string; messageIds: string[] };
      if (!p.conversationId || !Array.isArray(p.messageIds)) return;
      await markRead(auth.userId, p.conversationId, p.messageIds).catch(() => undefined);
    });

    socket.on('chat:delivered', async (payload) => {
      const p = (payload ?? {}) as { messageIds: string[] };
      if (!Array.isArray(p.messageIds)) return;
      await markDelivered(auth.userId, auth.deviceId, p.messageIds).catch(() => undefined);
    });

    // ---------- calls ----------
    socket.on('call:invite', async (payload, cb) => {
      try {
        const p = (payload ?? {}) as { video?: boolean };
        const pair = await Pair.findOne({ status: 'active', $or: [{ userAId: auth.userId }, { userBId: auth.userId }] }).lean();
        if (!pair) return fail(cb, 'Only paired users can call', 'forbidden');
        const calleeId = String(pair.userAId) === auth.userId ? String(pair.userBId) : String(pair.userAId);
        const caller = await User.findById(auth.userId).select('displayName').lean();
        const call = await Call.create({
          pairId: pair._id,
          callerId: auth.userId,
          calleeId,
          video: Boolean(p.video),
          status: 'ringing',
          startedAt: new Date(),
          expiresAt: new Date(Date.now() + 45_000),
        });
        const payloadOut = {
          callId: String(call._id),
          callerId: auth.userId,
          callerName: caller?.displayName ?? 'Student',
          video: Boolean(p.video),
          pairId: String(pair._id),
          ringSeconds: 45,
          serverNow: Date.now(),
        };
        io.to(pairRoom(String(pair._id))).emit('call:invite', payloadOut);
        void sendAlarmCall(calleeId, {
          callId: String(call._id),
          callerName: caller?.displayName ?? 'Student',
          video: Boolean(p.video),
          pairId: String(pair._id),
        });
        ack(cb)({ ok: true, ...payloadOut });
      } catch (err) {
        fail(cb, (err as Error).message);
      }
    });

    socket.on('call:accept', async (payload, cb) => {
      const p = (payload ?? {}) as { callId: string };
      const call = await Call.findById(p.callId).catch(() => null);
      if (!call) return fail(cb, 'Call not found');
      if (String(call.calleeId) !== auth.userId) return fail(cb, 'Not the callee', 'forbidden');
      call.status = 'accepted';
      call.answeredAt = new Date();
      call.expiresAt = new Date(Date.now() + 24 * 3600 * 1000);
      await call.save();
      socket.to(pairRoom(String(call.pairId))).emit('call:accept', { callId: String(call._id), by: auth.userId });
      ack(cb)({ ok: true, iceServersHint: 'GET /calls/ice-servers' });
    });

    socket.on('call:reject', async (payload, cb) => {
      const p = (payload ?? {}) as { callId: string };
      const call = await Call.findById(p.callId).catch(() => null);
      if (!call) return fail(cb, 'Call not found');
      call.status = 'rejected';
      call.endedAt = new Date();
      await call.save();
      socket.to(pairRoom(String(call.pairId))).emit('call:reject', { callId: String(call._id), by: auth.userId });
      ack(cb)({ ok: true });
    });

    socket.on('call:cancel', async (payload, cb) => {
      const p = (payload ?? {}) as { callId: string };
      const call = await Call.findById(p.callId).catch(() => null);
      if (!call) return fail(cb, 'Call not found');
      if (String(call.callerId) !== auth.userId) return fail(cb, 'Not the caller', 'forbidden');
      call.status = 'ended';
      call.endedAt = new Date();
      await call.save();
      socket.to(pairRoom(String(call.pairId))).emit('call:cancel', { callId: String(call._id) });
      ack(cb)({ ok: true });
    });

    socket.on('call:offer', async (payload) => relayCall(socket, auth, 'call:offer', payload));
    socket.on('call:answer', async (payload) => relayCall(socket, auth, 'call:answer', payload));
    socket.on('call:ice', async (payload) => relayCall(socket, auth, 'call:ice', payload));

    socket.on('call:end', async (payload, cb) => {
      const p = (payload ?? {}) as { callId: string };
      const call = await Call.findById(p.callId).catch(() => null);
      if (!call) return fail(cb, 'Call not found');
      call.status = 'ended';
      call.endedAt = new Date();
      await call.save();
      io.to(pairRoom(String(call.pairId))).emit('call:end', { callId: String(call._id), by: auth.userId });
      ack(cb)({ ok: true });
    });

    socket.on('disconnect', async () => {
      const pair = await Pair.findOne({ status: 'active', $or: [{ userAId: auth.userId }, { userBId: auth.userId }] }).lean();
      if (pair) {
        socket.to(pairRoom(String(pair._id))).emit('presence:updated', {
          userId: auth.userId,
          online: false,
          at: Date.now(),
        });
      }
      await User.updateOne({ _id: auth.userId }, { $set: { lastSeenAt: new Date() } }).catch(() => undefined);
    });
  });
}

/** SDP/ICE relay. The server never reads or stores the payload. */
async function relayCall(
  socket: AuthedSocket,
  auth: SocketAuth,
  event: 'call:offer' | 'call:answer' | 'call:ice',
  payload: unknown,
): Promise<void> {
  const p = (payload ?? {}) as { callId?: string };
  if (!p.callId || !Types.ObjectId.isValid(p.callId)) return;
  const call = await Call.findById(p.callId).lean().catch(() => null);
  if (!call) return;
  if (String(call.callerId) !== auth.userId && String(call.calleeId) !== auth.userId) return;
  socket.to(pairRoom(String(call.pairId))).emit(event, { ...(payload as object), from: auth.userId });
}

async function deviceTouch(userId: string, deviceId: string): Promise<void> {
  await Device.updateOne({ userId, deviceId }, { $set: { lastActiveAt: new Date() } });
  await User.updateOne({ _id: userId }, { $set: { lastSeenAt: new Date() } });
}
