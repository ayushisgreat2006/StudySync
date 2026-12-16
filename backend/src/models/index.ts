import mongoose, { Schema, model, Document, Types } from 'mongoose';

export interface UserDoc extends Document {
  _id: Types.ObjectId;
  email: string;
  username: string;
  displayName: string;
  passwordHash: string;
  timezone: string;
  dailyGoalMinutes: number;
  streakFreezesPerMonth: number;
  settings: {
    theme: 'dark' | 'light' | 'system';
    antiCheatSeconds: number;
    ambientSound: string;
    autoDnd: boolean;
    showPresence: boolean;
  };
  chatPassword: {
    hash: string | null;
    decoyHash: string | null;
  };
  isDummy: boolean;
  lastSeenAt: Date | null;
  createdAt: Date;
  updatedAt: Date;
}

const userSchema = new Schema<UserDoc>(
  {
    email: { type: String, required: true, unique: true, lowercase: true, trim: true, index: true },
    username: { type: String, required: true, unique: true, lowercase: true, trim: true },
    displayName: { type: String, required: true, trim: true },
    passwordHash: { type: String, required: true, select: false },
    timezone: { type: String, default: 'UTC' },
    dailyGoalMinutes: { type: Number, default: 180, min: 0, max: 1440 },
    streakFreezesPerMonth: { type: Number, default: 2, min: 0, max: 5 },
    settings: {
      theme: { type: String, enum: ['dark', 'light', 'system'], default: 'dark' },
      antiCheatSeconds: { type: Number, default: 60, min: 0, max: 600 },
      ambientSound: { type: String, default: 'none' },
      autoDnd: { type: Boolean, default: false },
      showPresence: { type: Boolean, default: true },
    },
    chatPassword: {
      hash: { type: String, default: null, select: false },
      decoyHash: { type: String, default: null, select: false },
    },
    isDummy: { type: Boolean, default: false, index: true },
    lastSeenAt: { type: Date, default: null },
  },
  { timestamps: true },
);

export const User = model<UserDoc>('User', userSchema);

export interface DeviceDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  deviceId: string;
  name: string;
  platform: string;
  appVersion: string;
  fcmToken: string | null;
  chatPublicKey?: string;
  refreshTokenHash: string | null;
  revoked: boolean;
  lastActiveAt: Date;
  createdAt: Date;
}

const deviceSchema = new Schema<DeviceDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    deviceId: { type: String, required: true },
    name: { type: String, default: 'Phone' },
    platform: { type: String, default: 'android' },
    appVersion: { type: String, default: '' },
    fcmToken: { type: String, default: null },
    chatPublicKey: { type: String, select: false },
    refreshTokenHash: { type: String, default: null, select: false },
    revoked: { type: Boolean, default: false },
    lastActiveAt: { type: Date, default: Date.now },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);

deviceSchema.index({ userId: 1, deviceId: 1 }, { unique: true });
export const Device = model<DeviceDoc>('Device', deviceSchema);

export interface SubjectDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  name: string;
  color: string;
  icon: string;
  archived: boolean;
  order: number;
  createdAt: Date;
}

const subjectSchema = new Schema<SubjectDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    name: { type: String, required: true, trim: true, maxlength: 60 },
    color: { type: String, default: '#FFFFFF' },
    icon: { type: String, default: 'book' },
    archived: { type: Boolean, default: false },
    order: { type: Number, default: 0 },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
export const Subject = model<SubjectDoc>('Subject', subjectSchema);

export interface TopicDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  subjectId: Types.ObjectId;
  parentId: Types.ObjectId | null;
  name: string;
  done: boolean;
  order: number;
  createdAt: Date;
}

const topicSchema = new Schema<TopicDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    subjectId: { type: Schema.Types.ObjectId, ref: 'Subject', required: true, index: true },
    parentId: { type: Schema.Types.ObjectId, ref: 'Topic', default: null },
    name: { type: String, required: true, trim: true, maxlength: 140 },
    done: { type: Boolean, default: false },
    order: { type: Number, default: 0 },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
export const Topic = model<TopicDoc>('Topic', topicSchema);

export interface TaskDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  subjectId: Types.ObjectId | null;
  title: string;
  done: boolean;
  dateKey: string;
  order: number;
  carriedFrom: string | null;
  createdAt: Date;
}

const taskSchema = new Schema<TaskDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    subjectId: { type: Schema.Types.ObjectId, ref: 'Subject', default: null },
    title: { type: String, required: true, trim: true, maxlength: 200 },
    done: { type: Boolean, default: false },
    dateKey: { type: String, required: true, index: true },
    order: { type: Number, default: 0 },
    carriedFrom: { type: String, default: null },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
taskSchema.index({ userId: 1, dateKey: 1, order: 1 });
export const Task = model<TaskDoc>('Task', taskSchema);

export interface ExamDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  subjectId: Types.ObjectId | null;
  title: string;
  examDate: Date;
  dateKey: string;
  notes: string;
  createdAt: Date;
}

const examSchema = new Schema<ExamDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    subjectId: { type: Schema.Types.ObjectId, ref: 'Subject', default: null },
    title: { type: String, required: true, trim: true, maxlength: 200 },
    examDate: { type: Date, required: true },
    dateKey: { type: String, required: true, index: true },
    notes: { type: String, default: '', maxlength: 2000 },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
export const Exam = model<ExamDoc>('Exam', examSchema);

/** The single active/paused timer of a user. One doc per user max. */
export interface TimerDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  subjectId: Types.ObjectId | null;
  mode: 'stopwatch' | 'countdown' | 'pomodoro';
  targetMinutes: number;
  pomodoro: { focusMinutes: number; breakMinutes: number; rounds: number };
  status: 'running' | 'paused' | 'stopped';
  active: boolean;
  accumulatedMs: number;
  startedAt: Date | null;
  pausedAt: Date | null;
  createdAt: Date;
}

const timerSchema = new Schema<TimerDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    subjectId: { type: Schema.Types.ObjectId, ref: 'Subject', default: null },
    mode: { type: String, enum: ['stopwatch', 'countdown', 'pomodoro'], default: 'stopwatch' },
    targetMinutes: { type: Number, default: 0 },
    pomodoro: {
      focusMinutes: { type: Number, default: 25 },
      breakMinutes: { type: Number, default: 5 },
      rounds: { type: Number, default: 4 },
    },
    status: { type: String, enum: ['running', 'paused', 'stopped'], default: 'running' },
    active: { type: Boolean, default: true },
    accumulatedMs: { type: Number, default: 0 },
    startedAt: { type: Date, default: null },
    pausedAt: { type: Date, default: null },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
// Enforce ONE active timer per user at the database level.
timerSchema.index({ userId: 1, active: 1 }, { unique: true, partialFilterExpression: { active: true } });
export const Timer = model<TimerDoc>('Timer', timerSchema);

/** A finished study record. Midnight-spanning sessions produce 2+ docs. */
export interface SessionDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  subjectId: Types.ObjectId | null;
  dateKey: string;
  startedAt: Date;
  endedAt: Date;
  seconds: number;
  mode: string;
  source: 'server' | 'client-sync';
  clientId: string | null;
  createdAt: Date;
}

const sessionSchema = new Schema<SessionDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    subjectId: { type: Schema.Types.ObjectId, ref: 'Subject', default: null },
    dateKey: { type: String, required: true },
    startedAt: { type: Date, required: true },
    endedAt: { type: Date, required: true },
    seconds: { type: Number, required: true, min: 0 },
    mode: { type: String, default: 'stopwatch' },
    source: { type: String, enum: ['server', 'client-sync'], default: 'server' },
    clientId: { type: String, default: null },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
sessionSchema.index({ userId: 1, dateKey: 1 });
sessionSchema.index({ userId: 1, subjectId: 1, dateKey: 1 });
sessionSchema.index({ userId: 1, clientId: 1 }, { unique: true, partialFilterExpression: { clientId: { $type: 'string' } } });
export const Session = model<SessionDoc>('Session', sessionSchema);

export interface GroupDoc extends Document {
  _id: Types.ObjectId;
  name: string;
  inviteCode: string;
  ownerId: Types.ObjectId;
  memberIds: Types.ObjectId[];
  createdAt: Date;
}

const groupSchema = new Schema<GroupDoc>(
  {
    name: { type: String, required: true, trim: true, maxlength: 60 },
    inviteCode: { type: String, required: true, unique: true, index: true },
    ownerId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    memberIds: [{ type: Schema.Types.ObjectId, ref: 'User' }],
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
export const Group = model<GroupDoc>('StudyGroup', groupSchema);

export interface PairDoc extends Document {
  _id: Types.ObjectId;
  userAId: Types.ObjectId;
  userBId: Types.ObjectId;
  status: 'pending' | 'active' | 'ended';
  requestedBy: Types.ObjectId;
  minDailyMinutes: number;
  minDailyMinutesB: number;
  unlockDateA?: string;
  unlockDateB?: string;
  pendingMinDailyMinutes: number | null;
  pendingMinuteChangeBy: Types.ObjectId | null;
  streakCount: number;
  lastMetDateKey: string | null;
  freezesUsedThisMonth: number;
  freezeMonthKey: string;
  createdAt: Date;
}

const pairSchema = new Schema<PairDoc>(
  {
    userAId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    userBId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    status: { type: String, enum: ['pending', 'active', 'ended'], default: 'pending', index: true },
    requestedBy: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    minDailyMinutes: { type: Number, default: 180 },
    minDailyMinutesB: { type: Number, default: 180 },
    unlockDateA: String,
    unlockDateB: String,
    pendingMinDailyMinutes: { type: Number, default: null },
    pendingMinuteChangeBy: { type: Schema.Types.ObjectId, ref: 'User', default: null },
    streakCount: { type: Number, default: 0 },
    lastMetDateKey: { type: String, default: null },
    freezesUsedThisMonth: { type: Number, default: 0 },
    freezeMonthKey: { type: String, default: '' },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
pairSchema.index({ userAId: 1, userBId: 1, status: 1 });
export const Pair = model<PairDoc>('Pair', pairSchema);

export interface StreakDayDoc extends Document {
  _id: Types.ObjectId;
  pairId: Types.ObjectId;
  dateKey: string;
  aSeconds: number;
  bSeconds: number;
  met: boolean;
  frozen: boolean;
  computedAt: Date;
}

const streakDaySchema = new Schema<StreakDayDoc>(
  {
    pairId: { type: Schema.Types.ObjectId, ref: 'Pair', required: true, index: true },
    dateKey: { type: String, required: true },
    aSeconds: { type: Number, default: 0 },
    bSeconds: { type: Number, default: 0 },
    met: { type: Boolean, default: false },
    frozen: { type: Boolean, default: false },
    computedAt: { type: Date, default: Date.now },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
streakDaySchema.index({ pairId: 1, dateKey: 1 }, { unique: true });
export const StreakDay = model<StreakDayDoc>('StreakDay', streakDaySchema);

export interface ConversationDoc extends Document {
  _id: Types.ObjectId;
  pairId: Types.ObjectId;
  memberIds: Types.ObjectId[];
  lastMessageAt: Date;
  createdAt: Date;
}

const conversationSchema = new Schema<ConversationDoc>(
  {
    pairId: { type: Schema.Types.ObjectId, ref: 'Pair', required: true, unique: true },
    memberIds: [{ type: Schema.Types.ObjectId, ref: 'User' }],
    lastMessageAt: { type: Date, default: Date.now },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
export const Conversation = model<ConversationDoc>('Conversation', conversationSchema);

export interface DeviceEnvelope {
  userId: Types.ObjectId | string;
  deviceId: string;
  ciphertext: string;
  iv: string;
  messageType: number;
}

export interface MessageDoc extends Document {
  _id: Types.ObjectId;
  conversationId: Types.ObjectId;
  pairId: Types.ObjectId;
  senderId: Types.ObjectId;
  senderDeviceId: string;
  clientId: string;
  kind: 'text' | 'media' | 'poll' | 'view-once' | 'sticker';
  envelopes: DeviceEnvelope[];
  meta: Record<string, unknown>;
  replyToId: Types.ObjectId | null;
  reactions: { userId: Types.ObjectId; emoji: string }[];
  deliveredTo: string[];
  readBy: Types.ObjectId[];
  editedAt: Date | null;
  deletedAt: Date | null;
  pinned: boolean;
  expiresAt: Date | null;
  createdAt: Date;
}

const messageSchema = new Schema<MessageDoc>(
  {
    conversationId: { type: Schema.Types.ObjectId, ref: 'Conversation', required: true, index: true },
    pairId: { type: Schema.Types.ObjectId, ref: 'Pair', required: true, index: true },
    senderId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    senderDeviceId: { type: String, default: '' },
    clientId: { type: String, required: true },
    kind: { type: String, enum: ['text', 'media', 'poll', 'view-once', 'sticker'], default: 'text' },
    envelopes: [
      {
        userId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
        deviceId: { type: String, required: true },
        ciphertext: { type: String, required: true },
        iv: { type: String, default: '' },
        messageType: { type: Number, default: 3 },
      },
    ],
    meta: { type: Schema.Types.Mixed, default: {} },
    replyToId: { type: Schema.Types.ObjectId, ref: 'Message', default: null },
    reactions: [{ userId: { type: Schema.Types.ObjectId, ref: 'User' }, emoji: String }],
    deliveredTo: [{ type: String }],
    readBy: [{ type: Schema.Types.ObjectId, ref: 'User' }],
    editedAt: { type: Date, default: null },
    deletedAt: { type: Date, default: null },
    pinned: { type: Boolean, default: false },
    expiresAt: { type: Date, default: null },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
messageSchema.index({ conversationId: 1, clientId: 1 }, { unique: true });
messageSchema.index({ conversationId: 1, createdAt: -1 });
// TTL: disappearing messages and retention cleanup both use expiresAt.
messageSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });
export const Message = model<MessageDoc>('Message', messageSchema);

export interface KeyBundleDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  deviceId: string;
  registrationId: number;
  identityKey: string;
  signedPreKey: { keyId: number; publicKey: string; signature: string };
  oneTimePreKeys: { keyId: number; publicKey: string }[];
  updatedAt: Date;
}

const keyBundleSchema = new Schema<KeyBundleDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    deviceId: { type: String, required: true },
    registrationId: { type: Number, required: true },
    identityKey: { type: String, required: true },
    signedPreKey: {
      keyId: { type: Number, required: true },
      publicKey: { type: String, required: true },
      signature: { type: String, required: true },
    },
    oneTimePreKeys: [{ keyId: Number, publicKey: String }],
    updatedAt: { type: Date, default: Date.now },
  },
  { timestamps: false },
);
keyBundleSchema.index({ userId: 1, deviceId: 1 }, { unique: true });
export const KeyBundle = model<KeyBundleDoc>('KeyBundle', keyBundleSchema);

export interface CallDoc extends Document {
  _id: Types.ObjectId;
  pairId: Types.ObjectId;
  callerId: Types.ObjectId;
  calleeId: Types.ObjectId;
  video: boolean;
  status: 'ringing' | 'accepted' | 'rejected' | 'missed' | 'ended';
  startedAt: Date;
  answeredAt: Date | null;
  endedAt: Date | null;
  expiresAt: Date;
}

const callSchema = new Schema<CallDoc>(
  {
    pairId: { type: Schema.Types.ObjectId, ref: 'Pair', required: true, index: true },
    callerId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    calleeId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    video: { type: Boolean, default: false },
    status: { type: String, enum: ['ringing', 'accepted', 'rejected', 'missed', 'ended'], default: 'ringing' },
    startedAt: { type: Date, default: Date.now },
    answeredAt: { type: Date, default: null },
    endedAt: { type: Date, default: null },
    expiresAt: { type: Date, required: true },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
callSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });
export const Call = model<CallDoc>('Call', callSchema);

export interface NotificationDoc extends Document {
  _id: Types.ObjectId;
  userId: Types.ObjectId;
  type: string;
  title: string;
  body: string;
  data: Record<string, unknown>;
  createdAt: Date;
  expiresAt: Date;
}

const notificationSchema = new Schema<NotificationDoc>(
  {
    userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, index: true },
    type: { type: String, required: true },
    title: { type: String, default: '' },
    body: { type: String, default: '' },
    data: { type: Schema.Types.Mixed, default: {} },
    expiresAt: { type: Date, required: true },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
notificationSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });
export const AppNotification = model<NotificationDoc>('Notification', notificationSchema);

export const FcmToken = Device;
export type ObjectId = mongoose.Types.ObjectId;
