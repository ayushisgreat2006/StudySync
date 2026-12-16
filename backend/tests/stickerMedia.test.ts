import test from 'node:test';
import assert from 'node:assert/strict';
import { gzipSync } from 'node:zlib';
import { execFileSync } from 'node:child_process';
import { cachedSticker, stickerMedia } from '../src/services/stickerMedia';

test('TGS keeps animation data and rejects invalid and oversized archives', async () => {
  const json = JSON.stringify({ w: 512, h: 512, ip: 0, op: 60, fr: 30, layers: [] });
  const art = await stickerMedia('x.tgs', gzipSync(json));
  assert.equal(art.type, 'application/json');
  assert.equal(art.bytes.toString(), json);
  await assert.rejects(stickerMedia('x.tgs', gzipSync('{}')));
  await assert.rejects(stickerMedia('x.tgs', gzipSync(Buffer.alloc(2200000))));
  await assert.rejects(stickerMedia('x.webm', Buffer.alloc(24)));
});

test('VP9 WebM becomes looping WebP with multiple frames', async () => {
  const ffmpeg = require('@ffmpeg-installer/ffmpeg') as { path: string };
  const source = execFileSync(ffmpeg.path, ['-v','error','-f','lavfi','-i','testsrc2=size=64x64:rate=10',
    '-t','0.5','-c:v','libvpx-vp9','-threads','1','-f','webm','pipe:1']);
  const output = await stickerMedia('test.webm', source);
  assert.equal(output.type, 'image/webp');
  assert.ok(output.bytes.includes('ANIM'));
  assert.notEqual(output.bytes.indexOf('ANMF'), output.bytes.lastIndexOf('ANMF'));
});

test('cache shares active and completed downloads and permits a retry', async () => {
  let loads = 0;
  const load = async () => {
    loads++;
    return stickerMedia('a.webp', Buffer.from('RIFF0000WEBP'));
  };
  await assert.rejects(cachedSticker('sample', async () => { throw new Error(); }));
  await Promise.all([cachedSticker('sample', load), cachedSticker('sample', load)]);
  await cachedSticker('sample', load);
  assert.equal(loads, 1);
});
