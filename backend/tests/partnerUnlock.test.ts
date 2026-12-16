import test from 'node:test';
import assert from 'node:assert/strict';
import { Types } from 'mongoose';
import { Pair, Session, User } from '../src/models';
import { chatLockState, assertChatUnlocked } from '../src/services/streak';

test('partner grant opens only the recipient until their midnight without adding study time', async (t) => {
  const a = new Types.ObjectId();
  const b = new Types.ObjectId();
  const pair = new Pair({
    userAId: a, userBId: b, status: 'active', minDailyMinutes: 60,
    minDailyMinutesB: 90, unlockDateB: '2026-12-16',
  });
  t.mock.method(User, 'findById', () => ({
    select: () => ({ lean: async () => ({ timezone: 'Asia/Kolkata' }) }),
  }));
  t.mock.method(Pair, 'findOne', () => ({ sort: async () => pair }));
  t.mock.method(Session, 'aggregate', async () => [{ total: 100 }]);
  const before = Date.parse('2026-12-16T18:29:59Z');
  const recipient = await assertChatUnlocked(b, before);
  assert.equal(recipient.todaySeconds, 100);
  assert.equal(recipient.remainingSeconds, 0);
  assert.equal(recipient.minMinutes, 90);
  assert.equal((await chatLockState(a, before)).minMinutes, 60);
  await assert.rejects(assertChatUnlocked(a, before), { status: 423 });
  await assert.rejects(assertChatUnlocked(b, before + 1000), { status: 423 });
});
