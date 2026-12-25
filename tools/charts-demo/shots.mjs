// 展示頁截圖與檢查。先建置：node node_modules/next/dist/bin/next build --webpack tools/charts-demo
// 用法：node tools/charts-demo/shots.mjs <輸出資料夾> [寬度,寬度] [light,dark] [100,200] [只要哪些 data-shot，逗號分隔]
// 每張圖存成 <名稱>-<寬>-<主題>-<字級>.png，並列出疊在一起、超出畫面或被切掉的文字，以及頁面錯誤。
import { createServer } from 'node:http';
import { mkdirSync, readFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { chromium } from '@playwright/test';

const [out, widths = '360,834,1440', themes = 'light,dark', zooms = '100', only = ''] = process.argv.slice(2);
const root = path.join(import.meta.dirname, 'out'), want = only.split(',').filter(Boolean);
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.woff2': 'font/woff2' };
const server = createServer((req, res) => {
  const url = decodeURIComponent(new URL(req.url, 'http://x').pathname), file = path.join(root, url === '/' ? 'index.html' : url);
  if (!file.startsWith(root) || !existsSync(file)) return void res.writeHead(404).end();
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] ?? 'application/octet-stream' }).end(readFileSync(file));
}).listen(0, '127.0.0.1');
await new Promise((done) => server.once('listening', done));
const base = `http://127.0.0.1:${server.address().port}/`;
mkdirSync(out, { recursive: true });

const browser = await chromium.launch();
let bad = 0;
const jobs = widths.split(',').flatMap((w) => themes.split(',').flatMap((theme) => zooms.split(',').map((zoom) => [Number(w), theme, zoom])));
await Promise.all(jobs.map(async ([width, theme, zoom]) => {
  const page = await browser.newPage({ viewport: { width, height: 900 }, deviceScaleFactor: 2 });
  const report = (text) => { bad += 1; console.log(`${width} ${theme} ${zoom}%｜${text}`); };
  page.on('pageerror', (e) => report(`錯誤 ${e}`));
  page.on('console', (m) => m.type() === 'error' && !/404/.test(m.text()) && report(`console ${m.text().slice(0, 200)}`));
  await page.goto(`${base}?theme=${theme}`);
  await page.addStyleTag({ content: '@import url("https://fonts.googleapis.com/css2?family=Barlow:wght@400;500;600;700&family=Noto+Sans+TC:wght@400;500;600;700&display=swap");' });
  if (zoom !== '100') await page.addStyleTag({ content: `html{font-size:${zoom}%}` });
  await page.waitForLoadState('networkidle');
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(700);
  for (const el of await page.locator('[data-shot]').all()) {
    const name = await el.getAttribute('data-shot');
    if (want.length && !want.some((w) => name.startsWith(w))) continue;
    await el.screenshot({ path: `${out}/${name}-${width}-${theme}-${zoom}.png`, animations: 'disabled' });
    const found = await el.evaluate((node) => {
      const frame = node.getBoundingClientRect(), list = [];
      const seen = (n) => getComputedStyle(n).visibility !== 'hidden' && !n.closest('.sr-only') && getComputedStyle(n.closest('g') ?? n).opacity !== '0';
      const texts = [...node.querySelectorAll('svg text, p b, p span, dt, dd, li span, li small, li b, h2, button span')].filter((n) => seen(n) && n.textContent.trim() && !n.closest('table'));
      const box = (n) => { const r = document.createRange(); r.selectNodeContents(n); return n instanceof SVGElement ? n.getBoundingClientRect() : r.getBoundingClientRect(); };
      const boxes = texts.map((n) => [n, box(n)]);
      for (const [n, r] of boxes) if (r.right > frame.right + 1 || r.left < frame.left - 1) list.push(`超出畫面「${n.textContent}」`);
      for (let i = 0; i < boxes.length; i += 1) for (let j = i + 1; j < boxes.length; j += 1) {
        const [a, x] = boxes[i], [b, y] = boxes[j];
        if (a.contains(b) || b.contains(a)) continue;
        const w = Math.min(x.right, y.right) - Math.max(x.left, y.left), h = Math.min(x.bottom, y.bottom) - Math.max(x.top, y.top);
        if (w > 1 && h > Math.min(x.height, y.height) * 0.3) list.push(`重疊「${a.textContent}」與「${b.textContent}」`);
      }
      return [...new Set(list)];
    });
    for (const text of found) report(`${name}：${text}`);
  }
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - innerWidth);
  if (wide > 0) report(`整頁可以左右捲 ${wide}px`);
  await page.close();
}));
await browser.close();
server.close();
console.log(bad ? `找到 ${bad} 個問題` : '沒有重疊、超出畫面或頁面錯誤');
process.exit(bad ? 1 : 0);
