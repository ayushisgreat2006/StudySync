// Read-only database check: counts and the newest documents.
// Run: node --env-file=.env scripts/db-peek.mjs
import mongoose from 'mongoose';

const uri = process.env.MONGODB_URI;
if (!uri) {
  console.error('MONGODB_URI is missing');
  process.exit(1);
}

const db = mongoose.connection;

await mongoose.connect(uri, { serverSelectionTimeoutMS: 10000 });
console.log('database:', db.name);

const collections = await db.db.listCollections().toArray();
const names = collections.map((c) => c.name).sort();

const print = async (name, label, fields, limit = 5) => {
  const col = db.db.collection(name);
  const total = await col.countDocuments();
  console.log(`\n== ${label} (${name}): ${total} document(s)`);
  if (total === 0) return;
  const docs = await col
    .find({}, { projection: fields })
    .sort({ createdAt: -1, _id: -1 })
    .limit(limit)
    .toArray();
  for (const d of docs) {
    console.log(JSON.stringify(d));
  }
};

console.log('collections:', names.join(', ') || '(none)');

await print('users', 'Users', { username: 1, displayName: 1, email: 1, createdAt: 1 });
await print('studygroups', 'Groups', { name: 1, code: 1, ownerId: 1, members: 1, createdAt: 1 });
await print('pairs', 'Pairs', { status: 1, minMinutes: 1, users: 1, createdAt: 1 });
await print('devices', 'Devices', { platform: 1, label: 1, userId: 1, createdAt: 1 });
await print('timers', 'Timers', { userId: 1, active: 1, startedAt: 1, createdAt: 1 });
await print('sessions', 'Sessions', { userId: 1, seconds: 1, startedAt: 1, createdAt: 1 });

await mongoose.disconnect();
