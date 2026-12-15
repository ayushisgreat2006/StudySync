import { Router } from 'express';
import { Types } from 'mongoose';
import { Session, Subject, User } from '../models';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler } from '../middleware/validate';
import { localDateKey, previousDateKeyString } from '../utils/dateKey';

export const statsRouter = Router();

async function tzOf(userId: string): Promise<string> {
  const user = await User.findById(userId).select('timezone').lean();
  return user?.timezone ?? 'UTC';
}

function lastNDateKeys(today: string, n: number): string[] {
  const out: string[] = [];
  let cursor = today;
  for (let i = 0; i < n; i += 1) {
    out.unshift(cursor);
    cursor = previousDateKeyString(cursor);
  }
  return out;
}

/** One call that the home screen needs: today ring, week, subject split. */
statsRouter.get(
  '/summary',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const tz = await tzOf(userId);
    const today = localDateKey(Date.now(), tz);
    const user = await User.findById(userId).select('dailyGoalMinutes').lean();
    const uid = new Types.ObjectId(userId);

    const week = lastNDateKeys(today, 7);
    const [todayRows, weekRows, subjects] = await Promise.all([
      Session.aggregate<{ _id: string; total: number }>([
        { $match: { userId: uid, dateKey: today } },
        { $group: { _id: '$dateKey', total: { $sum: '$seconds' } } },
      ]),
      Session.aggregate<{ _id: string; total: number }>([
        { $match: { userId: uid, dateKey: { $in: week } } },
        { $group: { _id: '$dateKey', total: { $sum: '$seconds' } } },
      ]),
      Session.aggregate<{ _id: Types.ObjectId | null; total: number }>([
        { $match: { userId: uid, dateKey: { $gte: week[0] } } },
        { $group: { _id: '$subjectId', total: { $sum: '$seconds' } } },
      ]),
    ]);

    const subjectDocs = await Subject.find({ userId }).select('name color icon').lean();
    const byId = new Map(subjectDocs.map((s) => [String(s._id), s]));
    const dayMap = new Map(weekRows.map((r) => [r._id, r.total]));
    const todaySeconds = todayRows[0]?.total ?? 0;
    const goalSeconds = (user?.dailyGoalMinutes ?? 180) * 60;

    res.json({
      today,
      todaySeconds,
      goalSeconds,
      goalProgress: goalSeconds > 0 ? Math.min(1, todaySeconds / goalSeconds) : 0,
      week: week.map((k) => ({ dateKey: k, seconds: dayMap.get(k) ?? 0 })),
      subjects: subjects.map((s) => ({
        subjectId: s._id ? String(s._id) : null,
        name: s._id ? byId.get(String(s._id))?.name ?? 'Unknown' : 'No subject',
        color: s._id ? byId.get(String(s._id))?.color ?? '#888888' : '#888888',
        seconds: s.total,
      })),
    });
  }),
);

statsRouter.get(
  '/heatmap',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const tz = await tzOf(userId);
    const today = localDateKey(Date.now(), tz);
    const days = Math.min(Math.max(Number(req.query.days ?? 182) || 182, 7), 366);
    const keys = lastNDateKeys(today, days);
    const rows = await Session.aggregate<{ _id: string; total: number }>([
      { $match: { userId: new Types.ObjectId(userId), dateKey: { $in: keys } } },
      { $group: { _id: '$dateKey', total: { $sum: '$seconds' } } },
    ]);
    const map = new Map(rows.map((r) => [r._id, r.total]));
    const max = Math.max(1, ...rows.map((r) => r.total));
    res.json({
      days: keys.map((k) => ({ dateKey: k, seconds: map.get(k) ?? 0, level: Math.min(4, Math.ceil(((map.get(k) ?? 0) / max) * 4)) })),
    });
  }),
);

statsRouter.get(
  '/range',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const tz = await tzOf(userId);
    const today = localDateKey(Date.now(), tz);
    const range = String(req.query.range ?? 'week');
    const days = range === 'month' ? 30 : range === 'year' ? 365 : 7;
    const keys = lastNDateKeys(today, days);
    const rows = await Session.aggregate<{ _id: string; total: number }>([
      { $match: { userId: new Types.ObjectId(userId), dateKey: { $in: keys } } },
      { $group: { _id: '$dateKey', total: { $sum: '$seconds' } } },
    ]);
    const map = new Map(rows.map((r) => [r._id, r.total]));
    res.json({
      range,
      totalSeconds: rows.reduce((a, b) => a + b.total, 0),
      points: keys.map((k) => ({ dateKey: k, seconds: map.get(k) ?? 0 })),
    });
  }),
);

statsRouter.get(
  '/export.csv',
  requireAuth,
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    const rows = await Session.find({ userId }).sort({ startedAt: -1 }).limit(5000).lean();
    const subjects = await Subject.find({ userId }).select('name').lean();
    const nameById = new Map(subjects.map((s) => [String(s._id), s.name]));
    const lines = ['dateKey,subject,startedAt,endedAt,seconds,mode,source'];
    for (const r of rows) {
      const subject = r.subjectId ? nameById.get(String(r.subjectId)) ?? '' : '';
      lines.push(
        [
          r.dateKey,
          `"${subject.replace(/"/g, '""')}"`,
          r.startedAt.toISOString(),
          r.endedAt.toISOString(),
          r.seconds,
          r.mode,
          r.source,
        ].join(','),
      );
    }
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', 'attachment; filename="studysync-sessions.csv"');
    res.send(lines.join('\n'));
  }),
);
