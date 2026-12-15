import mongoose from 'mongoose';
import { Types } from 'mongoose';

const uri = process.env.MONGODB_URI;
if (!uri) throw new Error('MONGODB_URI missing');
await mongoose.connect(uri);

const User = mongoose.model('User', new mongoose.Schema({}, { strict: false }), 'users');
const Pair = mongoose.model('Pair', new mongoose.Schema({}, { strict: false }), 'pairs');
const Session = mongoose.model('Session', new mongoose.Schema({}, { strict: false }), 'sessions');

const ayush = await User.findOne({ email: 'pokimon0000999988887777@gmail.com' }).lean();
if (!ayush) throw new Error('ayush not found');
const ayushId = ayush._id;

// dummy partner
let dummy = await User.findOne({ email: 'buddy@studysync.test' }).lean();
if (!dummy) {
  dummy = await User.create({
    email: 'buddy@studysync.test',
    username: 'buddy',
    displayName: 'Study Buddy',
    password: 'x',
    timezone: 'UTC',
    dailyGoalMinutes: 180,
    isDummy: true,
  });
}
const dummyId = dummy._id;

// active pair
const existing = await Pair.findOne({ status: 'active', $or: [{ userAId: ayushId }, { userBId: ayushId }] });
if (!existing) {
  await Pair.create({
    userAId: ayushId,
    userBId: dummyId,
    status: 'active',
    requestedBy: ayushId,
    minDailyMinutes: 0,
    minDailyMinutesB: 0,
    freezeMonthKey: new Date().toISOString().slice(0, 7),
  });
}

// session today
const tz = ayush.timezone || 'UTC';
const now = new Date();
// date key UTC
const dateKey = now.toISOString().slice(0, 10);
const start = new Date(now.getTime() - 3600 * 1000);
await Session.create({
  userId: ayushId,
  subjectId: null,
  dateKey,
  startedAt: start,
  endedAt: now,
  seconds: 3600,
  mode: 'stopwatch',
  source: 'server',
  clientId: null,
});

console.log('done');
await mongoose.disconnect();
