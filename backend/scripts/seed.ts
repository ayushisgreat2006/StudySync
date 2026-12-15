/**
 * Dummy data seed. Only runs when ENABLE_DUMMY_DATA=true.
 * Creates a demo group with 6 dummy students and 14 days of study time.
 * Usage: npm run seed  (from backend/)
 */
import argon2 from 'argon2';
import { connectDb, disconnectDb } from '../src/config/db';
import { env } from '../src/config/env';
import { Group, Session, Subject, User } from '../src/models';
import { localDateKey, previousDateKeyString } from '../src/utils/dateKey';

const NAMES = [
  ['Mina', 'mina'],
  ['Jun', 'jun'],
  ['Ada', 'ada'],
  ['Ravi', 'ravi'],
  ['Sora', 'sora'],
  ['Nia', 'nia'],
] as const;

async function main(): Promise<void> {
  if (!env.enableDummyData) {
    console.log('ENABLE_DUMMY_DATA is false. Nothing seeded.');
    return;
  }
  await connectDb();
  const passwordHash = await argon2.hash(`dummy-${Math.random().toString(36).slice(2)}`);

  const groupName = 'Demo Study Room';
  let group = await Group.findOne({ name: groupName });
  if (!group) {
    group = await Group.create({
      name: groupName,
      inviteCode: 'DEMO2026',
      ownerId: (await User.findOne({ username: 'mina' }))?._id ?? undefined,
      memberIds: [],
    });
  }

  for (const [displayName, username] of NAMES) {
    let user = await User.findOne({ username });
    if (!user) {
      user = await User.create({
        email: `${username}@example.invalid`,
        username,
        displayName,
        passwordHash,
        timezone: 'Asia/Kolkata',
        isDummy: true,
      });
      console.log(`created dummy user ${username}`);
    }
    if (!group.memberIds.some((m) => String(m) === String(user!._id))) {
      group.memberIds.push(user._id);
    }
    if (!group.ownerId) group.ownerId = user._id;

    let subject = await Subject.findOne({ userId: user._id, name: 'General' });
    if (!subject) {
      subject = await Subject.create({ userId: user._id, name: 'General', color: '#FFFFFF', icon: 'book' });
    }

    let cursor = localDateKey(Date.now(), 'Asia/Kolkata');
    for (let d = 0; d < 14; d += 1) {
      const existing = await Session.findOne({ userId: user._id, dateKey: cursor, source: 'server', clientId: null });
      if (!existing) {
        const minutes = 60 + Math.floor(Math.random() * 240);
        const startedAt = new Date(Date.now() - (d + 1) * 86400000);
        await Session.create({
          userId: user._id,
          subjectId: subject._id,
          dateKey: cursor,
          startedAt,
          endedAt: new Date(startedAt.getTime() + minutes * 60000),
          seconds: minutes * 60,
          mode: 'stopwatch',
          source: 'server',
        });
      }
      cursor = previousDateKeyString(cursor);
    }
  }

  await group.save();
  console.log(`group ${group.name} has ${group.memberIds.length} members, invite code ${group.inviteCode}`);
  await disconnectDb();
}

main().catch(async (err) => {
  console.error(err);
  await disconnectDb().catch(() => undefined);
  process.exit(1);
});
