// Pictures of the 12 skins for tools/make_skins_desktop.py: node render-desktop.mjs <dir with render.html + kit web files> <out>
// (headless Chromium, Playwright image). The sky and scene are the kit's own cv-skins.js at t = 0, as in render.mjs:
//   <id>.jpg        the chat wallpaper, 1920×1200 (Telegram Desktop fits it to the chat area: cover, centred)
//   <id>-cover.jpg  the first screen's cover, 1920×416 (208 px high in the window)
//   <id>-card.jpg   the card of the sheet «Оформление», 480×270
import { chromium } from 'playwright';
import fs from 'node:fs';
const [dir, out] = process.argv.slice(2);
const ids = ['vice-night', 'vice-day', 'vice-sunset', 'vice-ocean', 'vice-noir', 'vice-tropics', 'vice-xmas-night',
  'vice-xmas-day', 'dark', 'ff7', 'xmas-night', 'xmas-day'];
const kinds = [['', 1280, 800, 1.5, 86], ['-cover', 960, 208, 2, 84], ['-card', 320, 180, 1.5, 84]];
fs.mkdirSync(out, { recursive: true });
const browser = await chromium.launch();
for (const [suffix, width, height, deviceScaleFactor, quality] of kinds) {
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor });
  for (const id of ids) {
    await page.goto('file://' + dir + '/render.html?skin=' + id);
    await page.waitForFunction(() => document.querySelector('.cvsk-bg') !== null);
    await page.waitForTimeout(900);   // the scene picture loads asynchronously, then the frame is drawn again
    await page.screenshot({ path: `${out}/${id}${suffix}.jpg`, type: 'jpeg', quality });
  }
  await page.close();
  console.log('ok', suffix || 'wallpaper');
}
await browser.close();
