import { Router } from 'express';
import { z } from 'zod';
import { auth, requireAuth } from '../middleware/auth';
import { asyncHandler, validate } from '../middleware/validate';
import { AppError } from '../services/errors';

export const stickersRouter = Router();

const importSchema = z.object({ botToken: z.string().min(10).max(200), setName: z.string().min(1).max(120) });

interface TgFile {
  file_id: string;
  file_unique_id: string;
  width?: number;
  height?: number;
  is_animated?: boolean;
  is_video?: boolean;
  thumbnail?: { file_id: string };
}

/**
 * Uses the USER'S OWN bot token. The server never stores the token.
 * Returns sticker file ids plus a short-lived file URL. The client caches
 * stickers locally, so a re-import is rare.
 */
stickersRouter.post(
  '/import',
  requireAuth,
  validate(importSchema),
  asyncHandler(async (req, res) => {
    const { userId } = auth(req);
    void userId;
    const body = req.body as z.infer<typeof importSchema>;
    const base = `https://api.telegram.org/bot${body.botToken}`;

    const setRes = await fetch(`${base}/getStickerSet?name=${encodeURIComponent(body.setName)}`);
    const setJson = (await setRes.json()) as { ok: boolean; description?: string; result?: { name: string; title: string; stickers: TgFile[] } };
    if (!setJson.ok || !setJson.result) throw new AppError(400, setJson.description ?? 'Telegram rejected the sticker set');

    const stickers = setJson.result.stickers.slice(0, 120);
    const urls = await Promise.all(
      stickers.map(async (s) => {
        try {
          const fileRes = await fetch(`${base}/getFile?file_id=${encodeURIComponent(s.file_id)}`);
          const fileJson = (await fileRes.json()) as { ok: boolean; result?: { file_path: string } };
          if (!fileJson.ok || !fileJson.result) return { id: s.file_unique_id, url: null, animated: Boolean(s.is_animated), video: Boolean(s.is_video) };
          return {
            id: s.file_unique_id,
            url: `https://api.telegram.org/file/bot${body.botToken}/${fileJson.result.file_path}`,
            animated: Boolean(s.is_animated),
            video: Boolean(s.is_video),
          };
        } catch {
          return { id: s.file_unique_id, url: null, animated: Boolean(s.is_animated), video: Boolean(s.is_video) };
        }
      }),
    );

    res.json({ name: setJson.result.name, title: setJson.result.title, stickers: urls });
  }),
);
