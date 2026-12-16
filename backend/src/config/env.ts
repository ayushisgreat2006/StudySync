import 'dotenv/config';

function bool(v: string | undefined, fallback = false): boolean {
  if (v === undefined || v === '') return fallback;
  return v.toLowerCase() === 'true' || v === '1';
}

function required(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`Missing required env var: ${name}`);
  return v;
}

const isTest = process.env.NODE_TEST_CONTEXT !== undefined || process.env.NODE_ENV === 'test';

export const env = {
  isTest,
  port: Number(process.env.PORT ?? 8080),
  mongoUri: process.env.MONGODB_URI ?? '',
  jwtSecret: process.env.JWT_SECRET ?? (isTest ? 'test-access-secret' : ''),
  jwtRefreshSecret: process.env.JWT_REFRESH_SECRET ?? (isTest ? 'test-refresh-secret' : ''),
  fcmServiceAccountJson: process.env.FCM_SERVICE_ACCOUNT_JSON ?? '',
  turnUrl: process.env.TURN_URL ?? '',
  turnUsername: process.env.TURN_USERNAME ?? '',
  turnCredential: process.env.TURN_CREDENTIAL ?? '',
  cloudinaryCloudName: process.env.CLOUDINARY_CLOUD_NAME ?? '',
  cloudinaryApiKey: process.env.CLOUDINARY_API_KEY ?? '',
  cloudinaryApiSecret: process.env.CLOUDINARY_API_SECRET ?? '',
  enableMedia: bool(process.env.ENABLE_MEDIA, false),
  corsOrigin: process.env.CORS_ORIGIN ?? '*',
  enableDummyData: bool(process.env.ENABLE_DUMMY_DATA, false),
  get fcmEnabled(): boolean {
    return this.fcmServiceAccountJson.trim().length > 0;
  },
  get mediaEnabled(): boolean {
    return this.enableMedia && Boolean(this.cloudinaryCloudName && this.cloudinaryApiKey && this.cloudinaryApiSecret);
  },
};

export function assertRequiredEnv(): void {
  required('MONGODB_URI');
  required('JWT_SECRET');
  required('JWT_REFRESH_SECRET');
}

export const ACCESS_TOKEN_TTL = '15m';
export const REFRESH_TOKEN_TTL_DAYS = 30;
export const MESSAGE_RETENTION_DAYS = 30;
export const CALL_RETENTION_DAYS = 1;
export const NOTIFICATION_TTL_DAYS = 7;
