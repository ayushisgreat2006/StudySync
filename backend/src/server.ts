import http from 'http';
import { Server } from 'socket.io';
import { createApp } from './app';
import { connectDb } from './config/db';
import { env } from './config/env';
import { registerSockets } from './realtime/sockets';
import { initFcm } from './services/fcm';
import { startCron } from './jobs/cron';

async function main(): Promise<void> {
  if (!env.mongoUri) throw new Error('MONGODB_URI is not set. Copy backend/.env.example to backend/.env first.');
  if (!env.jwtSecret || !env.jwtRefreshSecret) throw new Error('JWT secrets are not set');

  await connectDb();
  await initFcm();

  const app = createApp();
  const server = http.createServer(app);
  const io = new Server(server, {
    cors: { origin: env.corsOrigin === '*' ? true : env.corsOrigin.split(','), credentials: true },
    pingInterval: 20000,
    pingTimeout: 25000,
    maxHttpBufferSize: 1e6,
  });
  registerSockets(io);
  startCron(io);

  server.listen(env.port, () => {
    console.log(`[studysync] listening on :${env.port}`);
  });

  const shutdown = async (signal: string): Promise<void> => {
    console.log(`[studysync] ${signal} received, closing`);
    io.close();
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 8000).unref();
  };
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
  process.on('SIGINT', () => void shutdown('SIGINT'));
}

main().catch((err) => {
  console.error('[studysync] fatal:', (err as Error).message);
  process.exit(1);
});
