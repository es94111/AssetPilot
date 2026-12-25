// 展示頁的操作檢查：滑鼠、鍵盤、觸控、看表格、隱藏金額、動畫不重播、減少動態、無障礙。
// 先建置展示頁（見 shots.mjs）。用法：node tools/charts-demo/check.mjs [截圖資料夾]
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { existsSync, mkdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { chromium } from '@playwright/test';

const out = process.argv[2], root = path.join(import.meta.dirname, 'out');
if (out) mkdirSync(out, { recursive: true });
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.woff2': 'font/woff2' };
const server = createServer((req, res) => {
  const url = decodeURIComponent(new URL(req.url, 'http://x').pathname), file = path.join(root, url === '/' ? 'index.html' : url);
  if (!file.startsWith(root) || !existsSync(file)) return void res.writeHead(404).end();
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] ?? 'application/octet-stream' }).end(readFileSync(file));
}).listen(0, '127.0.0.1');
await new Promise((done) => server.once('listening', done));
const base = `http://127.0.0.1:${server.address().port}/`;
const browser = await chromium.launch();
let failed = 0;
const test = async (name, options, run) => {
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2, ...options }), page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  try { await page.goto(base + (options.query ?? '')); await page.waitForTimeout(600); await run(page, context); assert.deepEqual(errors, []); console.log(`✔ ${name}`); }
  catch (e) { failed += 1; console.log(`✖ ${name}\n  ${String(e.message).slice(0, 600)}`); }
  await context.close();
};
const shot = (page, name) => page.locator(`[data-shot="${name}"]`);
const slider = (page, name) => shot(page, name).getByRole('slider');
const say = (el) => el.getAttribute('aria-valuetext');

await Promise.all([
  test('滑鼠移到哪天就顯示哪天，離開後復原', {}, async (page) => {
    const chart = slider(page, 'hero-base'), box = await chart.boundingBox();
    await page.mouse.move(box.x + (box.width * 8) / 31, box.y + box.height - 60);
    assert.equal(await say(chart), '12 月 8 日，累計 24,225，上月 22,068');
    assert.match(await shot(page, 'hero-base').innerText(), /12\/8/);
    if (out) await shot(page, 'hero-base').screenshot({ path: `${out}/scrub-hero.png` });
    await page.mouse.move(box.x + box.width - 60, box.y + box.height - 60);
    assert.match(await say(chart), /最多花到/);
    await page.mouse.move(5, 5);
    assert.doesNotMatch(await shot(page, 'hero-base').innerText(), /12\/8/);
  }),
  test('鍵盤：左右、Home、End、Esc', {}, async (page) => {
    for (const [name, first, last] of [['line-stock', '1/1，1,030', '12/24，1,465'], ['bars-flow', '2026 年 7 月，收入 68,500，支出 41,230，結餘 27,270', '2026 年 12 月，收入 68,500，支出 35,237，結餘 33,263']]) {
      const chart = slider(page, name);
      await chart.focus();
      await page.keyboard.press('Home'); assert.equal(await say(chart), first);
      await page.keyboard.press('ArrowLeft'); assert.equal(await say(chart), first);
      await page.keyboard.press('ArrowRight'); assert.notEqual(await say(chart), first);
      if (out) await shot(page, name).screenshot({ path: `${out}/key-${name}.png` });
      await page.keyboard.press('End'); assert.equal(await say(chart), last);
      await page.keyboard.press('Escape');
    }
    const heat = slider(page, 'heat-month');
    await heat.focus();
    await page.keyboard.press('ArrowUp'); assert.equal(await say(heat), '12/17 週四，276');
    await page.keyboard.press('ArrowLeft'); assert.equal(await say(heat), '12/16 週三，841');
    if (out) await shot(page, 'heat-month').screenshot({ path: `${out}/key-heat.png` });
  }),
  test('買賣點會寫進數值', {}, async (page) => {
    const chart = slider(page, 'line-stock');
    await chart.focus(); await page.keyboard.press('Home'); await page.keyboard.press('ArrowRight'); await page.keyboard.press('ArrowRight');
    assert.match(await say(chart), /買 30 1,055/);
  }),
  test('拖曳時版面高度不變', { viewport: { width: 360, height: 800 } }, async (page) => {
    for (const name of ['hero-base', 'hero-huge', 'line-stock', 'line-compare', 'bars-flow', 'heat-month', 'segments']) {
      const el = shot(page, name), chart = slider(page, name), before = (await el.boundingBox()).height;
      await chart.focus();
      for (const key of ['Home', 'ArrowRight', 'ArrowRight', 'End']) { await page.keyboard.press(key); assert.equal((await el.boundingBox()).height, before, `${name} 按 ${key}`); }
    }
  }),
  test('觸控：水平拖曳接管，放手 2 秒後復原；點一下也會顯示', { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true }, async (page, context) => {
    const chart = slider(page, 'hero-base'), cdp = await context.newCDPSession(page);
    await chart.scrollIntoViewIfNeeded();
    const box = await chart.boundingBox(), y = box.y + box.height / 2;
    const touch = (type, x) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y }] });
    const rest = await say(chart);
    await touch('touchStart', box.x + 100);
    await touch('touchMove', box.x + 104); assert.equal(await say(chart), rest, '移動 4px 還不該接管');
    for (const x of [120, 140, 160]) await touch('touchMove', box.x + x);
    assert.notEqual(await say(chart), rest);
    if (out) await shot(page, 'hero-base').screenshot({ path: `${out}/touch-hero.png` });
    await touch('touchEnd');
    await page.waitForTimeout(1200); assert.notEqual(await say(chart), rest, '放手後要留 2 秒');
    await page.waitForTimeout(1100); assert.equal(await say(chart), rest);
    await touch('touchStart', box.x + 60); await touch('touchEnd');
    assert.notEqual(await say(chart), rest);
  }),
  test('看表格與看圖切換', {}, async (page) => {
    for (const name of ['hero-base', 'line-net', 'bars-flow', 'segments', 'heat-month', 'line-stock']) {
      const el = shot(page, name);
      await el.getByRole('button', { name: '看表格' }).click();
      assert.ok(await el.getByRole('table').isVisible(), name);
      if (out) await el.screenshot({ path: `${out}/table-${name}.png` });
      await el.getByRole('button', { name: '看圖' }).click();
      assert.equal(await el.getByRole('table').count(), 0);
    }
  }),
  test('隱藏金額：文字、座標、報讀、表格都沒有金額', {}, async (page) => {
    for (const name of ['hero-hidden', 'line-hidden', 'bars-hidden']) {
      const el = shot(page, name), chart = slider(page, name);
      const secret = /\d,\d{3}|\d ?[萬億]|\b(910|850|829)\b/;
      const all = async () => el.evaluate((node) => node.innerHTML.replace(/\s(d|points|transform|style|x|y|id|class|width|height|[xy][12]|c[xy]|fill|clip-path|stroke|stroke-dasharray)="[^"]*"/g, ''));
      assert.doesNotMatch(await all(), secret, name);
      await chart.focus(); await page.keyboard.press('Home'); assert.doesNotMatch(await all(), secret, name);
      await el.getByRole('button', { name: '看表格' }).click(); assert.doesNotMatch(await all(), secret, `${name} 表格`);
    }
  }),
  test('更新數字不重播動畫；減少動態時不動', { reducedMotion: 'no-preference' }, async (page, context) => {
    // 等第一次進場真的播完再開始數。
    await page.waitForFunction(() => document.querySelectorAll('[data-shot] svg').length > 30 && document.getAnimations().length === 0);
    await page.waitForTimeout(500);
    await page.evaluate(() => { window.played = 0; document.addEventListener('animationstart', () => { window.played += 1; }); });
    const before = await shot(page, 'hero-base').innerText();
    await page.getByRole('button', { name: /更新數字/ }).click();
    await page.waitForTimeout(300);
    assert.notEqual(await shot(page, 'hero-base').innerText(), before);
    assert.equal(await page.evaluate(() => window.played), 0, '更新數字時重播了動畫');
    const calm = await context.newPage();
    await calm.emulateMedia({ reducedMotion: 'reduce' });
    await calm.addInitScript(() => { window.names = []; document.addEventListener('animationstart', (e) => window.names.push(e.animationName)); });
    await calm.goto(base); await calm.waitForTimeout(500);
    assert.deepEqual(await calm.evaluate(() => window.names), [], '減少動態時仍有動畫');
  }),
  test('視窗變窄時圖會跟著縮，不會撐開版面', {}, async (page) => {
    for (const width of [834, 390, 360]) {
      await page.setViewportSize({ width, height: 900 }); await page.waitForTimeout(150);
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), String(width));
    }
  }),
  ...['light', 'dark'].map((theme) => test(`無障礙自動檢查（${theme}）`, { query: `?theme=${theme}` }, async (page) => {
    const { violations } = await new AxeBuilder({ page }).disableRules(['region', 'landmark-one-main', 'page-has-heading-one', 'heading-order']).analyze();
    assert.deepEqual(violations.map((v) => `${v.id}：${v.nodes.slice(0, 3).map((n) => `${n.target} ${n.any[0]?.message ?? ''}`).join(' / ')}`), []);
  })),
]);
await browser.close();
server.close();
process.exit(failed ? 1 : 0);
