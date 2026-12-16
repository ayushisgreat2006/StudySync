import test from 'node:test';
import assert from 'node:assert/strict';
import { Types } from 'mongoose';
import { Pair, Session, Timer, User } from '../src/models';
import { stopTimer } from '../src/services/timer';

test('delayed Stop uses the tap instant, splits at midnight and never closes another timer', async (t) => {
  const uid = String(new Types.ObjectId());
  const start = Date.parse('2026-12-15T23:58:00Z');
  const end = start + 180000;
  const doc = new Timer({ userId: uid, startedAt: new Date(start), active: true, status: 'running' });
  const id = String(doc._id);
  const writes: string[] = [];
  t.mock.method(Timer, 'findOne', async () => doc.active ? doc : null);
  t.mock.method(doc, 'save', async () => doc);
  t.mock.method(User, 'findById', () => ({ select: () => ({ lean: async () => ({ timezone: 'UTC' }) }) }));
  t.mock.method(Pair, 'findOne', () => ({ sort: async () => null }));
  t.mock.method(Session, 'insertMany', async (rows: { clientId: string }[]) => {
    writes.push(...rows.map(row => row.clientId));
  });
  await stopTimer(uid, end, 'server', String(new Types.ObjectId()));
  assert.equal(doc.active, true);
  assert.equal(writes.length, 0);
  const result = await stopTimer(uid, end, 'server', id);
  assert.equal(result.seconds, 180);
  assert.equal(doc.active, false);
  await stopTimer(uid, end, 'server', id);
  assert.deepEqual(writes, [`timer:${id}:2026-12-15`, `timer:${id}:2026-12-16`]);
});
