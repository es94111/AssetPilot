#!/usr/bin/env node
// 由 design/icon/ 的原稿產生網頁與 App 的全部圖示：
//
//   npm run icons
//
// 原稿都是 1024×1024 的 SVG（small 是 32×32）：
//   full          一般。滿版不透明，圓角由系統裁切
//   dark          iPhone 深色桌面
//   small         瀏覽器分頁，另外簡化過，不能用大圖直接縮小
//   mono          單色外形：Android 跟著桌布變色的圖示、網頁通知的小圖
//   web-maskable  安裝成網頁 App 時用，重點在直徑 80% 的圓裡
//   android-fg    Android 前景，沒有背景
//
// 背景一定放在 <g id="bg">，這裡會把它單獨拿出來或拿掉。
import fs from 'node:fs';
import path from 'node:path';
import sharp from 'sharp';

const root = path.resolve(import.meta.dirname, '..');
const at = (file) => path.join(root, file);
const read = (name) => fs.readFileSync(at(`design/icon/${name}.svg`), 'utf8').trim();
const BG = /<g id="bg">.*?<\/g>/s;

const sources = Object.fromEntries(['full', 'dark', 'small', 'mono', 'web-maskable', 'android-fg'].map((name) => [name, read(name)]));
for (const name of ['full', 'dark', 'web-maskable']) if (!BG.test(sources[name])) throw new Error(`${name}.svg 沒有 <g id="bg">`);

/** 只留背景，或只留背景以外的部分。 */
const onlyBackground = (svg) => {
  const [open] = svg.match(/<svg[^>]*>/), defs = svg.match(/<defs>.*?<\/defs>/s)?.[0] ?? '';
  return `${open}${defs}${svg.match(BG)[0]}</svg>`;
};
const withoutBackground = (svg) => svg.replace(BG, '');
/** 自己切好圓角的版本，給不會幫忙裁切的地方用。 */
const rounded = (svg) => {
  const size = Number(svg.match(/viewBox="0 0 (\d+)/)[1]);
  return svg
    .replace(/<svg[^>]*>/, (open) => `${open}\n<clipPath id="tile"><rect width="${size}" height="${size}" rx="${size * 0.225}"/></clipPath>\n<g clip-path="url(#tile)">`)
    .replace(/<\/svg>$/, '</g>\n</svg>');
};
const white = (svg) => svg.replace(/#000(?:000)?\b/g, '#fff');

const draw = (svg, size) => {
  const side = Number(svg.match(/viewBox="0 0 (\d+)/)[1]);
  return sharp(Buffer.from(svg), { density: (72 * size) / side }).resize(size, size);
};
const png = { compressionLevel: 9 };
const save = (file, data) => {
  fs.mkdirSync(path.dirname(at(file)), { recursive: true });
  fs.writeFileSync(at(file), data);
};
const image = async (file, svg, size, change = (picture) => picture) => save(file, await change(draw(svg, size)).png(png).toBuffer());
/** 沒有透明度。App Store 不收有透明度的圖示。 */
const solid = (color = '#000') => (picture) => picture.flatten({ background: color }).removeAlpha();

/** 多種尺寸放進同一個 .ico，每一張都是 PNG。 */
async function ico(file, entries) {
  const images = await Promise.all(entries.map(([svg, size]) => draw(svg, size).ensureAlpha().png(png).toBuffer()));
  const head = Buffer.alloc(6 + 16 * images.length);
  head.writeUInt16LE(1, 2);
  head.writeUInt16LE(images.length, 4);
  let offset = head.length;
  images.forEach((data, index) => {
    const start = 6 + 16 * index, size = entries[index][1];
    head.writeUInt8(size, start);
    head.writeUInt8(size, start + 1);
    head.writeUInt16LE(1, start + 4);
    head.writeUInt16LE(32, start + 6);
    head.writeUInt32LE(data.length, start + 8);
    head.writeUInt32LE(offset, start + 12);
    offset += data.length;
  });
  save(file, Buffer.concat([head, ...images]));
}

const logo = `${rounded(sources.full)}\n`, tab = `${rounded(sources.small)}\n`;
for (const file of ['public/logo.svg', 'logo.svg', 'mobile/assets/brand/logo.svg']) save(file, logo);
for (const file of ['public/favicon.svg', 'favicon.svg']) save(file, tab);
await ico('app/favicon.ico', [[tab, 16], [tab, 32], [tab, 48]]);

// 網頁。換圖時檔名要換，安裝過的網頁 App 才會更新，所以檔名有編號。
await image('public/icons/icon-192-v9.png', logo, 192);
await image('public/icons/icon-512-v9.png', logo, 512);
await image('public/icons/maskable-512-v9.png', sources['web-maskable'], 512, solid());
await image('public/icons/apple-touch-icon-v9.png', sources.full, 180, solid());
await image('public/icons/badge-96.png', white(sources.mono), 96);

// iPhone：一般、深色、跟著桌布染色。染色版只看亮度，深色版的圖在黑底上最清楚。
const ios = 'mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset';
await image(`${ios}/AppIcon.png`, sources.full, 1024, solid());
await image(`${ios}/AppIcon-Dark.png`, sources.dark, 1024, solid());
await image(`${ios}/AppIcon-Tinted.png`, withoutBackground(sources.dark), 1024, (picture) => solid()(picture).greyscale());
const shape = { idiom: 'universal', platform: 'ios', size: '1024x1024' };
const look = (value) => [{ appearance: 'luminosity', value }];
save(`${ios}/Contents.json`, `${JSON.stringify({
  images: [
    { filename: 'AppIcon.png', ...shape },
    { appearances: look('dark'), filename: 'AppIcon-Dark.png', ...shape },
    { appearances: look('tinted'), filename: 'AppIcon-Tinted.png', ...shape },
  ],
  info: { author: 'xcode', version: 1 },
}, null, 2)}\n`);

// Android：背景、前景、單色三層，邊長 108dp；ic_launcher.png 給不看三層的地方。
const android = 'mobile/android/app/src/main/res';
for (const [density, scale] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
  await image(`${android}/drawable-${density}/ic_launcher_background.png`, onlyBackground(sources.full), 108 * scale, solid());
  await image(`${android}/drawable-${density}/ic_launcher_foreground.png`, sources['android-fg'], 108 * scale);
  await image(`${android}/drawable-${density}/ic_launcher_monochrome.png`, sources.mono, 108 * scale);
  await image(`${android}/mipmap-${density}/ic_launcher.png`, logo, 48 * scale);
}

// 商店與說明文件。
await image('mobile/assets/play-store/icon-512.png', sources.full, 512, solid());
for (const name of ['app-dark', 'app-light', 'web']) await image(`docs/marketing-screenshots/${name}/public/app-icon.png`, logo, 1024);

console.log('圖示都產生好了。');
