// Chat wallpapers of the 12 skins for tools/make_skins.py: node render.mjs <dir with render.html + kit web files> <out dir>
// (headless Chromium, Playwright image; 540×1080 CSS px at 2× = 1080×2160, JPEG). The sky and scene are drawn by the
// kit's cv-skins.js — the same formulas as CvSkinSky on Android — at t = 0 (no motion behind messages).
import { chromium } from 'playwright';
import fs from 'node:fs';
const [dir, out] = process.argv.slice(2);
const ids = ['vice-night', 'vice-day', 'vice-sunset', 'vice-ocean', 'vice-noir', 'vice-tropics', 'vice-xmas-night',
  'vice-xmas-day', 'dark', 'ff7', 'xmas-night', 'xmas-day'];
fs.mkdirSync(out, { recursive: true });
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 540, height: 1080 }, deviceScaleFactor: 2 });
for (const id of ids) {
  await page.goto('file://' + dir + '/render.html?skin=' + id);
  await page.waitForFunction(() => document.querySelector('.cvsk-bg') !== null);
  await page.waitForTimeout(1500);   // the scene picture loads asynchronously, then the frame is drawn again
  await page.screenshot({ path: `${out}/${id}.jpg`, type: 'jpeg', quality: 86 });
  console.log('ok', id);
}
await browser.close();
