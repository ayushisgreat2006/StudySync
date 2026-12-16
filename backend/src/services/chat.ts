import { Types } from 'mongoose';
import { Conversation, Device, Message, Pair, User } from '../models';
import type { MessageDoc } from '../models';
import { AppError } from './errors';
import { assertChatUnlocked } from './streak';
import { emitToConversation, emitToPair, emitToUser } from '../realtime/hub';
import { sendChatReminder } from './fcm';

export interface EnvelopeInput {
  deviceId: string;
  ciphertext: string;
  iv: string;
  messageType: number;
}

export interface SendMessageInput {
  clientId: string;
  kind: 'text' | 'media' | 'poll' | 'view-once' | 'sticker';
  envelopes: EnvelopeInput[];
  meta?: Record<string, unknown>;
  replyToId?: string | null;
  ttlSeconds?: number | null;
}

/** The pair must be active and the conversation must belong to it. */
export async function getConversationForUser(userId: string) {
  const uid = new Types.ObjectId(userId);
  const pair = await Pair.findOne({ status: 'active', $or: [{ userAId: uid }, { userBId: uid }] }).sort({ createdAt: -1 });
  if (!pair) throw new AppError(403, 'Chat needs an active study pair');
  let conversation = await Conversation.findOne({ pairId: pair._id });
  if (!conversation) {
    conversation = await Conversation.create({
      pairId: pair._id,
      memberIds: [pair.userAId, pair.userBId],
      lastMessageAt: new Date(),
    });
  }
  return { conversation, pair };
}

function view(msg: MessageDoc, userId: string, deviceId: string) {
  const mine = msg.envelopes.find((e) => String(e.userId) === userId && e.deviceId === deviceId);
  return {
    id: String(msg._id),
    conversationId: String(msg.conversationId),
    senderId: String(msg.senderId),
    clientId: msg.clientId,
    kind: msg.kind,
    envelope: mine ? { ciphertext: mine.ciphertext, iv: mine.iv, messageType: mine.messageType } : null,
    envelopeCount: msg.envelopes.length,
    meta: msg.deletedAt ? {} : msg.meta,
    replyToId: msg.replyToId ? String(msg.replyToId) : null,
    reactions: msg.reactions.map((r) => ({ userId: String(r.userId), emoji: r.emoji })),
    deliveredTo: msg.deliveredTo,
    readBy: msg.readBy.map(String),
    editedAt: msg.editedAt,
    deletedAt: msg.deletedAt,
    pinned: msg.pinned,
    expiresAt: msg.expiresAt,
    createdAt: msg.createdAt,
  };
}

/**
 * Send a message. The server enforces the study lock and fans the
 * ciphertext out to EVERY device of BOTH users. It never sees plaintext.
 */
export async function sendMessage(
  userId: string,
  deviceId: string,
  input: SendMessageInput,
  now = Date.now(),
): Promise<{ message: ReturnType<typeof view>; conversationId: string; pairId: string }> {
  await assertChatUnlocked(new Types.ObjectId(userId), now);
  const { conversation, pair } = await getConversationForUser(userId);

  const [existing, devices] = await Promise.all([
    Message.findOne({ conversationId: conversation._id, clientId: input.clientId }),
    Device.find({ userId: { $in: [pair.userAId, pair.userBId] }, revoked: false })
      .select('userId deviceId +chatPublicKey').lean(),
  ]);
  if (existing) {
    return { message: view(existing, userId, deviceId), conversationId: String(conversation._id), pairId: String(pair._id) };
  }

  const recipients = new Map(devices.map(d => [d.deviceId, d]));
  const sender = recipients.get(deviceId);
  for (const e of input.envelopes) {
    if (!recipients.has(e.deviceId)) throw new AppError(400, 'Unknown recipient device');
    if (e.messageType === 4 && (!sender?.chatPublicKey || String(sender.userId) !== userId || sender.chatPublicKey !== e.iv)) {
      throw new AppError(400, 'Register this device before sending');
    }
  }

  const expiresAt = input.ttlSeconds && input.ttlSeconds > 0 ? new Date(now + input.ttlSeconds * 1000) : null;

  const msg = await Message.create({
    conversationId: conversation._id,
    pairId: pair._id,
    senderId: new Types.ObjectId(userId),
    senderDeviceId: deviceId,
    clientId: input.clientId,
    kind: input.kind,
    envelopes: input.envelopes.map((e) => ({
      userId: recipients.get(e.deviceId)!.userId,
      deviceId: e.deviceId,
      ciphertext: e.ciphertext,
      iv: e.iv,
      messageType: e.messageType,
    })),
    meta: input.meta ?? {},
    replyToId: input.replyToId ? new Types.ObjectId(input.replyToId) : null,
    reactions: [],
    deliveredTo: [],
    readBy: [],
    expiresAt,
  });

  conversation.lastMessageAt = new Date(now);
  await conversation.save();

  emitToConversation(String(conversation._id), 'chat:new', {
    conversationId: String(conversation._id),
    messageId: String(msg._id),
    senderId: userId,
    clientId: input.clientId,
    createdAt: now,
  });

  const partnerId = String(pair.userAId) === userId ? String(pair.userBId) : String(pair.userAId);
  void sendChatReminder(partnerId);

  return { message: view(msg, userId, deviceId), conversationId: String(conversation._id), pairId: String(pair._id) };
}

/** Page of messages for one device. Requires an unlocked chat. */
export async function listMessages(
  userId: string,
  deviceId: string,
  opts: { after?: string; before?: string; limit?: number; query?: string },
  now = Date.now(),
) {
  await assertChatUnlocked(new Types.ObjectId(userId), now);
  const { conversation } = await getConversationForUser(userId);
  const limit = Math.min(Math.max(opts.limit ?? 40, 1), 100);
  const filter: Record<string, unknown> = {
    conversationId: conversation._id,
    $or: [{ expiresAt: null }, { expiresAt: { $gt: new Date(now) } }],
  };
  if (opts.before && Types.ObjectId.isValid(opts.before)) {
    filter._id = { $lt: new Types.ObjectId(opts.before) };
  }
  if (opts.after && Types.ObjectId.isValid(opts.after)) {
    filter._id = { $gt: new Types.ObjectId(opts.after) };
  }
  const rows = await Message.find(filter).sort({ _id: -1 }).limit(limit);
  return {
    conversationId: String(conversation._id),
    messages: rows.reverse().map((m) => view(m, userId, deviceId)),
    serverNow: now,
  };
}

async function requireOwnMessage(messageId: string, userId: string) {
  const msg = await Message.findById(messageId);
  if (!msg) throw new AppError(404, 'Message not found');
  if (String(msg.senderId) !== userId) throw new AppError(403, 'Not your message');
  return msg;
}

/** Edit: replace the envelopes, bump editedAt, notify all devices of both users. */
export async function editMessage(
  userId: string,
  deviceId: string,
  messageId: string,
  envelopes: EnvelopeInput[],
): Promise<void> {
  await assertChatUnlocked(new Types.ObjectId(userId));
  const msg = await requireOwnMessage(messageId, userId);
  const old = new Map(msg.envelopes.map((e) => [e.deviceId, e]));
  msg.envelopes = envelopes.map((e) => {
    const prev = old.get(e.deviceId);
    return {
      userId: prev?.userId ?? new Types.ObjectId(userId),
      deviceId: e.deviceId,
      ciphertext: e.ciphertext,
      iv: e.iv,
      messageType: e.messageType,
    };
  });
  msg.editedAt = new Date();
  await msg.save();
  emitToConversation(String(msg.conversationId), 'chat:edited', { messageId, editedAt: msg.editedAt, clientId: msg.clientId });
  void deviceId;
}

/**
 * Delete for everyone. Unconditional and instant on all devices of BOTH
 * users, so nothing stays readable on a second phone.
 */
export async function deleteForEveryone(userId: string, messageId: string): Promise<void> {
  const msg = await requireOwnMessage(messageId, userId);
  msg.envelopes = [];
  msg.meta = {};
  msg.deletedAt = new Date();
  msg.expiresAt = new Date();
  await msg.save();
  emitToConversation(String(msg.conversationId), 'chat:deleted', {
    messageId,
    clientId: msg.clientId,
    forEveryone: true,
  });
  emitToPair(String(msg.pairId), 'chat:deleted', { messageId, clientId: msg.clientId, forEveryone: true });
}

export async function reactToMessage(
  userId: string,
  messageId: string,
  emoji: string,
): Promise<void> {
  await assertChatUnlocked(new Types.ObjectId(userId));
  const msg = await Message.findById(messageId);
  if (!msg) throw new AppError(404, 'Message not found');
  const uid = new Types.ObjectId(userId);
  const idx = msg.reactions.findIndex((r) => String(r.userId) === userId);
  if (idx >= 0 && msg.reactions[idx].emoji === emoji) msg.reactions.splice(idx, 1);
  else if (idx >= 0) msg.reactions[idx].emoji = emoji;
  else msg.reactions.push({ userId: uid, emoji });
  await msg.save();
  emitToConversation(String(msg.conversationId), 'chat:reaction', {
    messageId,
    reactions: msg.reactions.map((r) => ({ userId: String(r.userId), emoji: r.emoji })),
  });
}

export async function markRead(userId: string, conversationId: string, messageIds: string[]): Promise<void> {
  const uid = new Types.ObjectId(userId);
  await Message.updateMany(
    { _id: { $in: messageIds.map((m) => new Types.ObjectId(m)) }, conversationId },
    { $addToSet: { readBy: uid, deliveredTo: String(userId) } },
  );
  emitToConversation(conversationId, 'chat:read', { userId, messageIds, at: Date.now() });
}

export async function markDelivered(userId: string, deviceId: string, messageIds: string[]): Promise<void> {
  await Message.updateMany(
    { _id: { $in: messageIds.map((m) => new Types.ObjectId(m)) } },
    { $addToSet: { deliveredTo: `${userId}:${deviceId}` } },
  );
  emitToUser(userId, 'chat:delivered', { userId, deviceId, messageIds });
}

export async function setPinned(userId: string, messageId: string, pinned: boolean): Promise<void> {
  const msg = await Message.findById(messageId);
  if (!msg) throw new AppError(404, 'Message not found');
  const pair = await Pair.findById(msg.pairId).lean();
  if (!pair || (String(pair.userAId) !== userId && String(pair.userBId) !== userId)) {
    throw new AppError(403, 'Not your conversation');
  }
  msg.pinned = pinned;
  await msg.save();
  emitToConversation(String(msg.conversationId), 'chat:pinned', { messageId, pinned });
}

export async function typing(userId: string, conversationId: string, isTyping: boolean): Promise<void> {
  emitToConversation(conversationId, 'chat:typing', { userId, isTyping, at: Date.now() });
}

/** Ids of devices that still need an envelope for this conversation partner. */
export async function partnerDeviceIds(userId: string): Promise<string[]> {
  const pair = await Pair.findOne({ status: 'active', $or: [{ userAId: userId }, { userBId: userId }] }).lean();
  if (!pair) return [];
  const partnerId = String(pair.userAId) === userId ? pair.userBId : pair.userAId;
  const devices = await Device.find({ userId: partnerId, revoked: false }).select('deviceId').lean();
  return devices.map((d) => d.deviceId);
}

export async function displayNameOf(userId: string): Promise<string> {
  const u = await User.findById(userId).select('displayName').lean();
  return u?.displayName ?? 'Student';
}
