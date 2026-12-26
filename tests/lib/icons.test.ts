// 圖示由 npm run icons 產生。這裡檢查各平台會退件或顯示錯誤的地方。
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import sharp from 'sharp';

const ios = 'mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset';
const android = 'mobile/android/app/src/main/res';

test('manifest、頁面與 service worker 寫的圖都在，尺寸和說的一樣', async () => {
  const { icons } = JSON.parse(readFileSync('public/manifest.webmanifest', 'utf8'));
  assert.deepEqual(icons.map(({ purpose }: { purpose: string }) => purpose), ['any', 'any', 'maskable']);
  for (const { src, sizes } of icons) {
    const { width, height } = await sharp(`public${src}`).metadata();
    assert.equal(`${width}x${height}`, sizes, src);
  }
  for (const file of ['app/layout.tsx', 'public/sw.js']) {
    const used = readFileSync(file, 'utf8').match(/\/icons\/[\w-]+\.png/g) ?? [];
    assert.ok(used.length > 0);
    for (const icon of used) assert.ok(existsSync(`public${icon}`), `${file} 用到不存在的 ${icon}`);
  }
});

test('會被裁切或送到商店的圖沒有透明度', async () => {
  for (const [file, size] of [
    ['public/icons/maskable-512-v9.png', 512], ['public/icons/apple-touch-icon-v9.png', 180], ['mobile/assets/play-store/icon-512.png', 512],
    [`${ios}/AppIcon.png`, 1024], [`${ios}/AppIcon-Dark.png`, 1024], [`${ios}/AppIcon-Tinted.png`, 1024], [`${android}/drawable-xxxhdpi/ic_launcher_background.png`, 432],
  ] as const) {
    const { width, height, hasAlpha } = await sharp(file).metadata();
    assert.deepEqual([width, height, hasAlpha], [size, size, false], file);
  }
});

test('iPhone 有一般、深色與染色三種，每一張都在', () => {
  const { images } = JSON.parse(readFileSync(`${ios}/Contents.json`, 'utf8'));
  assert.deepEqual(images.map((image: { appearances?: { value: string }[] }) => image.appearances?.[0].value ?? 'any'), ['any', 'dark', 'tinted']);
  for (const { filename } of images) assert.ok(existsSync(`${ios}/${filename}`), filename);
});

test('Android 的重點都在直徑 66dp 的圓裡，單色圖示有外形', async () => {
  const xml = readFileSync(`${android}/mipmap-anydpi-v26/ic_launcher.xml`, 'utf8');
  for (const layer of ['foreground', 'monochrome']) {
    const inset = Number(xml.match(new RegExp(`ic_launcher_${layer}"\\s+android:inset="(\\d+)%"`))![1]) / 100;
    const { data, info } = await sharp(`${android}/drawable-xxxhdpi/ic_launcher_${layer}.png`).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    let far = 0, inked = 0;
    for (let y = 0; y < info.height; y++) for (let x = 0; x < info.width; x++) {
      if (data[(y * info.width + x) * 4 + 3] < 128) continue;
      inked++;
      far = Math.max(far, Math.hypot(x + 0.5 - info.width / 2, y + 0.5 - info.height / 2));
    }
    const diameter = (far * 2 / info.width) * 108 * (1 - 2 * inset);
    assert.ok(diameter <= 66.5, `${layer} 的直徑是 ${diameter.toFixed(1)}dp`);
    const covered = inked / (info.width * info.height);
    assert.ok(covered > 0.1 && covered < 0.7, `${layer} 占 ${(covered * 100).toFixed(0)}%，不是一塊方形或空白`);
  }
});

test('三份標誌相同，瀏覽器分頁的圖示有 16、32、48', () => {
  const logo = readFileSync('public/logo.svg', 'utf8');
  assert.equal(readFileSync('logo.svg', 'utf8'), logo);
  assert.equal(readFileSync('mobile/assets/brand/logo.svg', 'utf8'), logo);
  assert.equal(readFileSync('favicon.svg', 'utf8'), readFileSync('public/favicon.svg', 'utf8'));
  const ico = readFileSync('app/favicon.ico');
  assert.deepEqual([...Array(ico.readUInt16LE(4))].map((_, index) => ico[6 + 16 * index]), [16, 32, 48]);
});
