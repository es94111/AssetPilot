// 介紹首頁用的畫面：對著示範帳本拍，存成 WebP。首頁、交易、記一筆、帳戶、投資改版後重拍一次。
//   BASE=http://localhost:3000 TOKEN=<示範帳號的 authToken> node tools/public-shots.mjs [輸出資料夾]
// 圖片會公開，只能對著示範帳本拍。天空固定在下午，其他都是當下的真畫面。
import { mkdirSync, statSync } from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright';
import sharp from 'sharp';

const { BASE, TOKEN } = process.env;
if (!BASE || !TOKEN) throw new Error('請設定 BASE 與 TOKEN');
const out = path.resolve(process.argv[2] || 'components/public/shots');
mkdirSync(out, { recursive: true });

const DEVICES = {
  desktop: { viewport: { width: 1280, height: 800 }, deviceScaleFactor: 1.5 },
  phone: { viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true },
};
const settle = async (page) => {
  await page.waitForLoadState('networkidle');
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(700);
};
const PAGES = {
  home: (page) => page.goto(`${BASE}/dashboard`),
  transactions: (page) => page.goto(`${BASE}/finance/transactions`),
  accounts: (page) => page.goto(`${BASE}/finance/accounts`),
  invest: (page) => page.goto(`${BASE}/stocks/portfolio`),
  add: async (page) => {
    await page.goto(`${BASE}/dashboard`);
    await settle(page);
    await page.getByRole('button', { name: '記一筆', exact: true }).filter({ visible: true }).first().click();
    await page.getByRole('dialog').waitFor();
    await settle(page);
    await page.keyboard.type('120+45');
    // 等「存好」可以按，建議的分類也出來了。
    await page.waitForTimeout(1200);
  },
};

// 半夜拍的話，記一筆會多一行「現在是半夜」的提醒，所以時間固定在今天下午兩點半。
const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Taipei' }).format(new Date());
// 日期欄位由瀏覽器自己畫，介面是中文才會寫成 2026/12/25。
const browser = await chromium.launch({ env: { ...process.env, LANG: 'zh_TW.UTF-8', LANGUAGE: 'zh_TW' } });
const cookie = { name: 'authToken', value: TOKEN, url: BASE, httpOnly: true };

// 先更新股價，現價、走勢圖和各頁的總資產才會是同一天的。
const setup = await browser.newContext({ locale: 'zh-TW' });
await setup.addCookies([cookie]);
const first = await setup.newPage();
await first.goto(`${BASE}/stocks/portfolio`);
await first.getByRole('button', { name: '更新股價' }).click();
await settle(first);
await first.waitForTimeout(3000);
await setup.close();

await Promise.all(Object.entries(DEVICES).flatMap(([device, options]) => ['light', 'dark'].map(async (theme) => {
  const context = await browser.newContext({ ...options, colorScheme: theme, locale: 'zh-TW', timezoneId: 'Asia/Taipei', reducedMotion: 'reduce' });
  await context.addCookies([cookie]);
  await context.addInitScript((value) => localStorage.setItem('theme', value), theme);
  for (const [name, open] of Object.entries(PAGES)) {
    const page = await context.newPage();
    await page.clock.install({ time: new Date(`${today}T14:30:00+08:00`) });
    await page.route(/\/api\/home(\?|$)/, async (route) => {
      const response = await route.fetch();
      await route.fulfill({ response, json: { ...await response.json(), hour: 14 } });
    });
    await open(page);
    await settle(page);
    const file = path.join(out, `${name}-${device}-${theme}.webp`);
    await sharp(await page.screenshot({ animations: 'disabled', caret: 'hide' })).resize({ width: device === 'phone' ? 600 : 1600 }).webp({ quality: 80, effort: 6 }).toFile(file);
    console.log(`${path.basename(file)} ${Math.round(statSync(file).size / 1024)} KB`);
    await page.close();
  }
  await context.close();
})));
await browser.close();
