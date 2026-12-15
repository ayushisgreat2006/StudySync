import mongoose from 'mongoose';
import { env } from '../config/env';

export async function connectDb(uri?: string): Promise<void> {
  const target = uri ?? env.mongoUri;
  if (!target) throw new Error('MONGODB_URI is empty');
  mongoose.set('strictQuery', true);
  await mongoose.connect(target, { serverSelectionTimeoutMS: 15000 });
}

export async function disconnectDb(): Promise<void> {
  await mongoose.disconnect();
}

export function isDbConnected(): boolean {
  return mongoose.connection.readyState === 1;
}
