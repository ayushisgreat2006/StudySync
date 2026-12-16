import { Router } from 'express';
import { z } from 'zod';
import { requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { cachedSticker, stickerMedia } from '../services/stickerMedia';
import { AppError } from '../services/errors';

export const stickersRouter = Router();

const pack = z.object({ animated: z.boolean().default(false), setName: z.string().regex(/^[A-Za-z0-9_]{1,120}$/) });
const file = z.object({ fileId: z.string().regex(/^[A-Za-z0-9_-]{1,512}$/) });
const maxBytes = 512 * 1024;

function token(): string {
  const value = process.env.TELEGRAM_BOT_TOKEN;
  if (!value) throw new AppError(503, 'Telegram import is not configured');
  return value;
}

async function request(url: string) {
  try {
    const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(10000) });
    if (response.ok) return response;
  } catch {
    // Never propagate exception URLs containing the bot credential.
  }
  throw new AppError(502, 'Telegram could not load this pack or sticker');
}

interface Sticker {
  file_id: string;
  is_animated?: boolean;
  is_video?: boolean;
}

// Only send identifiers. Resolve the temporary download path on demand.
stickersRouter.post('/import', requireAuth, validate(pack), asyncHandler(async (req, res) => {
  const response = await request(`https://api.telegram.org/bot${token()}/getStickerSet?name=${encodeURIComponent(req.body.setName)}`);
  const data = await response.json() as { result?: { title: string; stickers: Sticker[] } };
  if (!data.result) throw new AppError(404, 'Pack not found');
  const stickers = data.result.stickers.filter(s => req.body.animated || (!s.is_video && !s.is_animated)).slice(0, 120);
  res.json({ title: data.result.title, stickers: stickers.map(s => s.file_id) });
}));

stickersRouter.post('/file', requireAuth, validate(file), asyncHandler(async (req, res) => {
  const media = await cachedSticker(req.body.fileId, () => download(req.body.fileId));
  res.type(media.type).send(media.bytes);
}));

async function download(fileId: string) {
  const bot = token();
  const info = await request(`https://api.telegram.org/bot${bot}/getFile?file_id=${encodeURIComponent(fileId)}`);
  const data = await info.json() as { result?: { file_path?: string; file_size?: number } };
  const path = data.result?.file_path;
  if (!path || !/^stickers\/[A-Za-z0-9_-]+\.(?:webp|tgs|webm)$/i.test(path) || (data.result?.file_size ?? 0) > maxBytes) {
    throw new AppError(400, 'Unsupported sticker format or size');
  }
  const blob = await request(`https://api.telegram.org/file/bot${bot}/${path}`);
  const reader = blob.body?.getReader();
  if (!reader) throw new AppError(502, 'Missing sticker data');
  const chunks: Uint8Array[] = [];
  let size = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > maxBytes) {
      await reader.cancel();
      throw new AppError(413, 'Sticker too large');
    }
    chunks.push(value);
  }
  return stickerMedia(path, Buffer.concat(chunks));
}
