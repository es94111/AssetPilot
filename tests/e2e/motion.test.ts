// tests/e2e/motion.test.ts — 換頁、面板與深淺色的動態
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';
import { forget, played, recordMotion, settled as still } from './support/motion';
import { createE2ETransaction } from './support/testUser';

const PHONE = { width: 390, height: 844 };
const nav = (page: Page) => page.getByRole('navigation', { name: '主導覽列' });
const routes = async (page: Page) => (await played(page, 'shell-route')).map(({ duration }) => duration);
/** 帳本選好、資料也讀完了。 */
const ready = async (page: Page) => { await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/); await page.waitForLoadState('networkidle'); };

test('換頁的內容淡入 200 毫秒，按上一頁也會播，用鍵盤換頁不播', async ({ authedPage: page }) => {
  await recordMotion(page);
  await page.goto('/finance/budget');
  await ready(page);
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

test('離開首頁留下的天空，不會跑到後面才打開的頁面上', async ({ authedPage: page }) => {
  await recordMotion(page);
  await page.goto('/dashboard');
  await ready(page);
  // 用鍵盤離開首頁不播動畫，留下的天空要當場丟掉。
  await nav(page).getByRole('link', { name: '帳戶' }).focus();
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await forget(page);
  await nav(page).getByRole('link', { name: '交易' }).click();
  await expect(page).toHaveURL(/\/finance\/transactions$/);
  await expect.poll(async () => (await routes(page)).length).toBeGreaterThan(0);
  expect(await played(page, 'shell-sky')).toEqual([]);

  // 用滑鼠離開首頁照樣淡出，而且收得乾淨。
  await nav(page).getByRole('link', { name: '首頁' }).click();
  await expect(page.locator('.page-backdrop')).toHaveCount(1);
  await still(page);
  await forget(page);
  await nav(page).getByRole('link', { name: '交易' }).click();
  await expect.poll(async () => (await played(page, 'shell-sky')).length).toBe(1);
  await expect(page.locator('.page-backdrop')).toHaveCount(0);
});

for (const media of [{ reducedMotion: 'reduce' }, { forcedColors: 'active' }] as const) {
  test(`系統要求時換頁不動 ${Object.keys(media)[0]}`, async ({ authedPage: page }) => {
    await page.emulateMedia(media);
    await recordMotion(page);
    await page.goto('/dashboard');
    await ready(page);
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
    await ready(page);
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
    await ready(page);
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

  test('記一筆與待處理從底下升起，不是從中央放大', async ({ authedPage: page }) => {
    await page.goto('/dashboard');
    await ready(page);
    await page.evaluate(() => {
      const runs: string[] = [];
      (window as unknown as { runs: typeof runs }).runs = runs;
      addEventListener('transitionrun', (event) => { const box = event.target as HTMLElement; if (box.matches('.ui-dialog')) runs.push(`${box.hasAttribute('data-ending-style') ? 'out' : 'in'} ${event.propertyName} ${Math.round(new DOMMatrix(getComputedStyle(box).transform).f / box.offsetHeight * 100)}%`); }, true);
    });
    const runs = () => page.evaluate(() => (window as unknown as { runs: string[] }).runs.splice(0));
    const amount = page.locator('#transaction-amount');
    await page.getByRole('button', { name: '記一筆' }).last().tap();
    await expect(amount).toBeFocused();
    await still(page);
    expect(await runs()).toEqual(['in transform 100%']);
    expect((await page.locator('.txf-screen').boundingBox())!.y).toBe(0);
    await page.locator('.txf-screen').getByRole('button', { name: '關閉' }).tap();
    await expect(page.locator('.txf-screen')).toHaveCount(0);
    expect(await runs()).toEqual(['out transform 0%']);

    await page.getByRole('button', { name: /待處理/ }).first().tap();
    await expect(page.locator('.shell-todo')).toBeVisible();
    await still(page);
    expect(await runs()).toEqual(['in transform 100%']);
  });
});

test('換深淺色，選項馬上打勾，整個畫面一起換', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  await ready(page);
  await page.getByRole('button', { name: '外觀與帳號' }).click();
  for (const [name, dark] of [['深色', true], ['淺色', false], ['深色', true]] as const) {
    await page.getByRole('radio', { name }).check();
    await expect(page.locator('html')).toHaveClass(dark ? /dark-mode/ : /^(?!.*dark-mode)/);
  }
  await expect(page.locator('html')).not.toHaveAttribute('data-still', /.*/);
});

test('深淺色換到一半，按別的東西也算數', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await ready(page);
  const root = page.locator('html');
  const spot = async (name: string) => { const box = (await page.locator('label', { has: page.getByRole('radio', { name, exact: true }) }).boundingBox())!; return [box.x + box.width / 2, box.y + box.height / 2] as const; };
  const dark = await spot('深色'), green = await spot('綠漲紅跌');
  await page.mouse.click(...dark);
  await page.mouse.click(...green); // 中間不等，動畫還在播
  await expect(root).toHaveClass(/dark-mode/);
  await expect(root).toHaveAttribute('data-gain', 'green');
  await expect(root).not.toHaveAttribute('data-still', /.*/);
});

test('深淺色換到一半，按輸入框就能打字，按著 Ctrl 點連結還是開新分頁', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await ready(page);
  const at = async (label: string) => { const box = (await page.locator('label', { has: page.getByRole('radio', { name: label, exact: true }) }).boundingBox())!; return [box.x + box.width / 2, box.y + box.height / 2] as const; };
  const dark = await at('深色'), light = await at('淺色');
  // 設定頁沒有輸入框，借一個放在畫面上。
  await page.evaluate(() => {
    const input = Object.assign(document.createElement('input'), { id: 'probe' });
    input.style.cssText = 'position:fixed;left:400px;top:300px;width:200px;height:40px;z-index:99';
    const link = Object.assign(document.createElement('a'), { id: 'probe-link', href: '/more', textContent: '連結' });
    link.style.cssText = 'position:fixed;left:400px;top:360px;width:200px;height:40px;z-index:99';
    link.addEventListener('click', (event) => { event.preventDefault(); link.dataset.keys = String(event.ctrlKey || event.metaKey); });
    document.body.append(input, link);
  });
  await page.mouse.click(...dark);
  await page.mouse.click(500, 320);
  await expect(page.locator('#probe')).toBeFocused();
  await page.keyboard.type('午餐');
  await expect(page.locator('#probe')).toHaveValue('午餐');
  await expect(page.locator('html')).not.toHaveAttribute('data-still', /.*/);

  await page.mouse.click(...light);
  await page.keyboard.down('ControlOrMeta'); // Mac 是 ⌘，其他是 Ctrl
  await page.mouse.click(500, 380);
  await page.keyboard.up('ControlOrMeta');
  await expect(page.locator('#probe-link')).toHaveAttribute('data-keys', 'true');
});

test('用鍵盤連續換深淺色，最後一次播完以前元件自己的轉場都關著', async ({ authedPage: page }) => {
  await page.goto('/settings');
  await ready(page);
  await page.locator('label', { has: page.getByRole('radio', { name: '淺色', exact: true }) }).click();
  await expect(page.locator('html')).not.toHaveAttribute('data-still', /.*/);
  // 每次畫面換好的那一刻，記下元件的轉場有沒有關掉。
  await page.evaluate(() => {
    const seen: boolean[] = [];
    (window as unknown as { seen: typeof seen }).seen = seen;
    new MutationObserver(() => seen.push('still' in document.documentElement.dataset)).observe(document.documentElement, { attributeFilter: ['class'] });
  });
  await page.keyboard.press('ArrowRight');
  await page.waitForTimeout(70);
  await page.keyboard.press('ArrowLeft');
  await expect(page.locator('html')).not.toHaveClass(/dark-mode/);
  await expect(page.locator('html')).not.toHaveAttribute('data-still', /.*/);
  const seen = await page.evaluate(() => (window as unknown as { seen: boolean[] }).seen);
  expect(seen.length).toBeGreaterThanOrEqual(2);
  expect(seen).not.toContain(false);
});

test('搜尋：用滑鼠打開只淡入，用鍵盤打開馬上出現', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  await ready(page);
  await page.evaluate(() => {
    const runs: string[] = [];
    (window as unknown as { runs: typeof runs }).runs = runs;
    addEventListener('transitionrun', (event) => { if ((event.target as Element).matches('.shell-search, .ui-scrim')) runs.push(event.propertyName); }, true);
  });
  const runs = () => page.evaluate(() => [...new Set((window as unknown as { runs: string[] }).runs)]);
  const box = page.locator('.shell-search input');
  await page.keyboard.press('ControlOrMeta+k');
  await expect(box).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(box).toHaveCount(0);
  expect(await runs()).toEqual([]);

  await page.getByRole('button', { name: /搜尋/ }).first().click();
  await expect(box).toBeFocused();
  await expect.poll(runs).toEqual(['opacity']);
  await still(page);
  expect(await runs()).toEqual(['opacity']);
});

for (const [how, touch] of [['滑鼠', false], ['觸控', true]] as const) {
  test.describe(`取消刪除（${how}）`, () => {
    test.use(touch ? { viewport: PHONE, hasTouch: true, isMobile: true } : {});

    test('關閉中的確認視窗按到「刪除」不算，也不會按到下面那一層', async ({ authedPage: page, testUser }) => {
      const today = await page.evaluate(() => new Date().toLocaleDateString('sv', { timeZone: 'Asia/Taipei' }));
      const id = await createE2ETransaction(testUser.id, { amount: 120, date: today, note: '不能刪' });
      const removed: string[] = [];
      page.on('request', (request) => { if (request.url().endsWith('/batch-delete')) removed.push(request.url()); });
      await page.goto(`/finance/transactions?tx=${id}`);
      await page.addStyleTag({ content: ':root { --m-exit: 2s !important; }' }); // 關得慢一點，才確定下一次按的時候視窗還在
      const press = async (box: { x: number; y: number; width: number; height: number }) => {
        const at = [box.x + box.width / 2, box.y + box.height / 2] as const;
        await (touch ? page.touchscreen.tap(...at) : page.mouse.click(...at));
      };
      const dialog = page.locator('.ui-dialog');
      const open = async () => {
        await page.getByRole('button', { name: '刪除這筆' }).click();
        await expect(dialog).toHaveCSS('opacity', '1'); // 還沒淡入就關掉的話，沒有離場動畫，馬上就不見
      };
      await open();
      const no = (await dialog.getByRole('button', { name: '取消' }).boundingBox())!, yes = (await dialog.getByRole('button', { name: /^刪除/ }).boundingBox())!;
      await press(no);
      await expect(dialog).toHaveAttribute('data-ending-style', '');
      await press(yes);
      await expect(dialog).toHaveCount(0);
      await expect(page.getByRole('dialog', { name: /分類|編輯/ })).toHaveCount(0);

      if (!touch) { // 鍵盤：焦點在「刪除」時按 Esc，再按 Enter
        await open();
        await dialog.getByRole('button', { name: /^刪除/ }).focus();
        await page.keyboard.press('Escape');
        await page.keyboard.press('Enter');
        await expect(dialog).toHaveCount(0);
      }
      expect(removed).toEqual([]);

      // 之後再打開，照樣可以刪。
      await open();
      await dialog.getByRole('button', { name: /^刪除/ }).click();
      await expect.poll(() => removed.length).toBe(1);
    });
  });
}
