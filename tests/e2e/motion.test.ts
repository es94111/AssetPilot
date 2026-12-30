// tests/e2e/motion.test.ts — 換頁、面板與深淺色的動態
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';

const PHONE = { width: 390, height: 844 };
const nav = (page: Page) => page.getByRole('navigation', { name: '主導覽列' });

/** 記下每一次 element.animate 的名稱與長度。 */
const watchMotion = (page: Page) => page.addInitScript(() => {
  const seen: { id: string; duration: number }[] = [];
  (window as unknown as { motion: typeof seen }).motion = seen;
  const original = Element.prototype.animate;
  Element.prototype.animate = function (frames, options) {
    const animation = original.call(this, frames, options);
    queueMicrotask(() => seen.push({ id: animation.id, duration: Number(animation.effect!.getTiming().duration) }));
    return animation;
  };
});
const routes = (page: Page) => page.evaluate(() => (window as unknown as { motion: { id: string; duration: number }[] }).motion.filter(({ id }) => id === 'shell-route').map(({ duration }) => duration));
const forget = (page: Page) => page.evaluate(() => { (window as unknown as { motion: unknown[] }).motion.length = 0; });
const settled = async (page: Page) => { await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/); await page.waitForLoadState('networkidle'); };

test('換頁的內容淡入 200 毫秒，按上一頁也會播，用鍵盤換頁不播', async ({ authedPage: page }) => {
  await watchMotion(page);
  await page.goto('/finance/budget');
  await settled(page);
  expect(await routes(page)).toEqual([]);

  await nav(page).getByRole('link', { name: '帳戶' }).click();
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await expect.poll(async () => new Set(await routes(page))).toEqual(new Set([200]));

  await forget(page);
  await page.goBack();
  await expect(page).toHaveURL(/\/finance\/budget$/);
  await expect.poll(async () => new Set(await routes(page))).toEqual(new Set([200]));

  await forget(page);
  await nav(page).getByRole('link', { name: '帳戶' }).focus();
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await page.waitForTimeout(100);
  expect(await routes(page)).toEqual([]);
});

for (const media of [{ reducedMotion: 'reduce' }, { forcedColors: 'active' }] as const) {
  test(`系統要求時換頁不動 ${Object.keys(media)[0]}`, async ({ authedPage: page }) => {
    await page.emulateMedia(media);
    await watchMotion(page);
    await page.goto('/dashboard');
    await settled(page);
    await nav(page).getByRole('link', { name: '帳戶' }).click();
    await expect(page).toHaveURL(/\/finance\/accounts$/);
    await page.waitForTimeout(100);
    expect(await routes(page)).toEqual([]);
    await expect(page.locator('.page-backdrop')).toHaveCount(0);
  });
}

test.describe('手機', () => {
  test.use({ viewport: PHONE, hasTouch: true, isMobile: true });

  test('連點底部導覽，每一下都算數', async ({ authedPage: page }) => {
    await page.goto('/dashboard');
    await settled(page);
    await page.evaluate(() => {
      const hits: (string | null)[] = [];
      (window as unknown as { hits: typeof hits }).hits = hits;
      addEventListener('click', event => hits.push((event.target as Element).closest('a')?.getAttribute('href') ?? null), true);
    });
    const order = ['交易', '投資', '更多', '首頁', '交易', '投資', '更多'];
    const spots = await Promise.all(order.map(async name => (await nav(page).getByRole('link', { name }).boundingBox())!));
    for (const { x, y, width, height } of spots) {
      await page.touchscreen.tap(x + width / 2, y + height / 2);
      await page.waitForTimeout(90);
    }
    await expect(page).toHaveURL(/\/more$/);
    expect(await page.evaluate(() => (window as unknown as { hits: (string | null)[] }).hits)).toEqual([
      '/finance/transactions', '/stocks/portfolio', '/more', '/dashboard', '/finance/transactions', '/stocks/portfolio', '/more',
    ]);
    // 天空淡出後要收乾淨。
    await expect(page.locator('.page-backdrop')).toHaveCount(0);
  });

  test('明細面板滑進來，關閉時滑出去才消失', async ({ authedPage: page, testUser }) => {
    const today = await page.evaluate(() => new Date().toLocaleDateString('sv', { timeZone: 'Asia/Taipei' }));
    await createE2ETransaction(testUser.id, { amount: 120, date: today, note: '午餐' });
    await page.goto('/finance/transactions');
    await settled(page);
    await page.evaluate(() => {
      const runs: string[] = [];
      (window as unknown as { runs: typeof runs }).runs = runs;
      addEventListener('transitionrun', event => { if ((event.target as Element).matches('.ui-sheet') && event.propertyName === 'transform') runs.push((event.target as HTMLElement).hasAttribute('data-ending-style') ? 'out' : 'in'); }, true);
    });
    const runs = () => page.evaluate(() => (window as unknown as { runs: string[] }).runs);
    await page.getByRole('button', { name: /午餐/ }).first().tap();
    await expect(page.locator('.ui-sheet')).toBeVisible();
    await expect.poll(async () => new Set(await runs())).toEqual(new Set(['in']));
    await page.waitForTimeout(400);
    await page.locator('.ui-sheet').getByRole('button', { name: '關閉' }).tap();
    await expect(page.locator('.ui-sheet')).toHaveCount(0);
    expect(new Set(await runs())).toEqual(new Set(['in', 'out']));
  });
});

test('換深淺色，選項馬上打勾，整個畫面一起換', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  await settled(page);
  await page.getByRole('button', { name: '外觀與帳號' }).click();
  for (const [name, dark] of [['深色', true], ['淺色', false], ['深色', true]] as const) {
    await page.getByRole('radio', { name }).check();
    await expect(page.locator('html')).toHaveClass(dark ? /dark-mode/ : /^(?!.*dark-mode)/);
  }
  await expect(page.locator('html')).not.toHaveAttribute('data-still', /.*/);
});

test('深淺色換到一半，按別的東西也算數', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await settled(page);
  const root = page.locator('html');
  const spot = async (name: string) => { const box = (await page.locator('label', { has: page.getByRole('radio', { name, exact: true }) }).boundingBox())!; return [box.x + box.width / 2, box.y + box.height / 2] as const; };
  const dark = await spot('深色'), green = await spot('綠漲紅跌');
  await page.mouse.click(...dark);
  await page.mouse.click(...green); // 中間不等，動畫還在播
  await expect(root).toHaveClass(/dark-mode/);
  await expect(root).toHaveAttribute('data-gain', 'green');
  await expect(root).not.toHaveAttribute('data-still', /.*/);
});
