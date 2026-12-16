import { execFile } from 'node:child_process';
import { gunzipSync } from 'node:zlib';
import { AppError } from './errors';

export type StickerMedia = { type: 'image/webp' | 'application/json'; bytes: Buffer };

function invalid(): never {
  throw new AppError(400, 'Invalid sticker');
}

// TGS is gzipped Lottie. Bound expansion and accept self-contained vector art only.
function vector(bytes: Buffer): StickerMedia {
  try {
    const json = gunzipSync(bytes, { maxOutputLength: 2 * 1024 * 1024 });
    const data = JSON.parse(json.toString('utf8'));
    if (!Array.isArray(data.layers) || !(data.w > 0 && data.w <= 512 && data.h > 0 && data.h <= 512)
        || !(data.fr > 0 && data.fr <= 60) || !(data.op > data.ip && data.op - data.ip <= 240)
        || data.assets?.some((item: {p?: string; u?: string}) => item.p || item.u)) invalid();
    return { type: 'application/json', bytes: json };
  } catch { return invalid(); }
}

let converting = 0;
const waiting: Array<() => void> = [];

// Convert small VP9 stickers once, so scrolling doesn't allocate a video player per cell.
async function video(bytes: Buffer): Promise<Buffer> {
  if (bytes.readUInt32BE(0) !== 0x1a45dfa3) invalid();
  if (waiting.length >= 32) throw new AppError(503, 'Sticker conversion busy');
  if (converting >= 2) await new Promise<void>(resolve => waiting.push(resolve));
  else converting++;
  try {
    const ffmpeg = require('@ffmpeg-installer/ffmpeg') as { path: string };
    return await new Promise<Buffer>((resolve, reject) => {
      const child = execFile(ffmpeg.path, [
        '-v', 'error', '-protocol_whitelist', 'pipe', '-threads', '1', '-f', 'matroska',
        '-c:v', 'libvpx-vp9', '-i', 'pipe:0', '-an', '-sn', '-t', '3',
        '-vf', 'fps=20,scale=256:256:force_original_aspect_ratio=decrease',
        '-threads', '1', '-c:v', 'libwebp_anim', '-quality', '70', '-loop', '0', '-f', 'webp', 'pipe:1',
      ], { timeout: 10000, killSignal: 'SIGKILL', maxBuffer: 3 * 1024 * 1024, encoding: 'buffer' },
      (err, output) => {
        if (err || output.length < 12) reject(new AppError(422, 'Cannot decode video sticker'));
        else resolve(output);
      });
      child.stdin?.on('error', () => {}).end(bytes);
    });
  } finally {
    const next = waiting.shift();
    if (next) next();
    else converting--;
  }
}

export async function stickerMedia(path: string, input: Buffer): Promise<StickerMedia> {
  if (input.length < 12 || input.length > 512 * 1024) invalid();
  if (/\.tgs$/i.test(path)) return vector(input);
  const bytes = /\.webm$/i.test(path) ? await video(input) : input;
  if (bytes.toString('ascii', 0, 4) !== 'RIFF' || bytes.toString('ascii', 8, 12) !== 'WEBP') invalid();
  return { type: 'image/webp', bytes };
}

const cache = new Map<string, StickerMedia>();
const pending = new Map<string, Promise<StickerMedia>>();
let used = 0;
export async function cachedSticker(id: string, load: () => Promise<StickerMedia>) {
  const hit = cache.get(id);
  if (hit) {
    cache.delete(id);
    cache.set(id, hit);
    return hit;
  }
  const existing = pending.get(id);
  if (existing) return existing;
  if (pending.size >= 48) throw new AppError(503, 'Sticker server busy');
  const work = load().then(media => {
    used += media.bytes.length;
    cache.set(id, media);
    while (used > 24 * 1024 * 1024 || cache.size > 256) {
      const oldest = cache.keys().next().value!;
      used -= cache.get(oldest)!.bytes.length;
      cache.delete(oldest);
    }
    return media;
  }).finally(() => pending.delete(id));
  pending.set(id, work);
  return work;
}
