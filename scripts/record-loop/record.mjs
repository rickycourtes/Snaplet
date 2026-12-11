// Records the card hover loop: scene.html (every visual set from window.seek(ms))
// into assets/loop.webp, an animated WebP that plays once and rests on its last
// frame, and assets/loop-rest.webp, that last frame as a still.
// Uses the installed Google Chrome through playwright-core; set CHROME_PATH to
// use another Chromium.
// usage: npm run loop [-- out.webp width]
import { chromium } from 'playwright-core';
import sharp from 'sharp';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { dirname, join } from 'node:path';

const dir = dirname(fileURLToPath(import.meta.url));
const root = join(dir, '..', '..');
const out = process.argv[2] ?? join(root, 'assets/loop.webp');
const width = Number(process.argv[3] ?? 720);
const STEP = 60, END = 2520, HOLD = 2500;

const browser = await chromium.launch(process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : { channel: 'chrome' });
try {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: width / 1440 });
  await page.goto(pathToFileURL(join(dir, 'scene.html')).href);
  await page.evaluate(() => document.fonts.ready);
  const frames = [], delay = [];
  for (let t = 0; t <= END; t += STEP) {
    await page.evaluate((t) => seek(t), t);
    frames.push(await page.screenshot({ type: 'png' }));
    delay.push(t === END ? HOLD : STEP);
  }
  const meta = await sharp(frames[0]).metadata();
  const raw = await Promise.all(frames.map(f => sharp(f).ensureAlpha().raw().toBuffer()));
  await sharp(Buffer.concat(raw), { raw: { width: meta.width, height: meta.height * frames.length, channels: 4, pageHeight: meta.height } })
    .webp({ quality: 70, effort: 6, loop: 1, delay })
    .toFile(out);
  // The last frame doubles as the resting image, so the swap on hover doesn't jump.
  await sharp(frames.at(-1)).webp({ quality: 80, effort: 6 }).toFile(out.replace(/\.webp$/, '-rest.webp'));
  console.log(`wrote ${out} (${frames.length} frames)`);
} finally {
  await browser.close();
}
