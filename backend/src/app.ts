import express from 'express';
import helmet from 'helmet';
import cors from 'cors';
import rateLimit from 'express-rate-limit';
import { env } from './config/env';
import { errorHandler, notFoundHandler } from './middleware/validate';
import { authRouter } from './routes/auth.routes';
import { devicesRouter } from './routes/devices.routes';
import { subjectsRouter, topicsRouter } from './routes/subjects.routes';
import { tasksRouter } from './routes/tasks.routes';
import { examsRouter } from './routes/exams.routes';
import { timerRouter } from './routes/timer.routes';
import { statsRouter } from './routes/stats.routes';
import { groupsRouter } from './routes/groups.routes';
import { pairsRouter } from './routes/pairs.routes';
import { chatRouter } from './routes/chat.routes';
import { keysRouter } from './routes/keys.routes';
import { mediaRouter } from './routes/media.routes';
import { callsRouter } from './routes/calls.routes';
import { stickersRouter } from './routes/stickers.routes';

export function createApp(): express.Express {
  const app = express();

  app.set('trust proxy', 1);
  app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
  app.use(
    cors({
      origin: env.corsOrigin === '*' ? true : env.corsOrigin.split(',').map((s) => s.trim()),
      credentials: true,
    }),
  );
  app.use(express.json({ limit: '1mb' }));

  const globalLimiter = rateLimit({
    windowMs: 60_000,
    limit: 600,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
  });
  app.use(globalLimiter);

  app.get('/health', (_req, res) => {
    res.json({ ok: true, service: 'studysync-api', now: Date.now(), version: '1.0.0' });
  });

  app.use('/auth', authRouter);
  app.use('/devices', devicesRouter);
  app.use('/subjects', subjectsRouter);
  app.use('/topics', topicsRouter);
  app.use('/tasks', tasksRouter);
  app.use('/exams', examsRouter);
  app.use('/timer', timerRouter);
  app.use('/stats', statsRouter);
  app.use('/groups', groupsRouter);
  app.use('/pairs', pairsRouter);
  app.use('/chat', chatRouter);
  app.use('/keys', keysRouter);
  app.use('/media', mediaRouter);
  app.use('/calls', callsRouter);
  app.use('/stickers', stickersRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
