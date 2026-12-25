// tests/e2e/quick-add-phone.test.ts — 記一筆與編輯：手機、橫式、字級與深淺色
import type { Locator } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';
import { amount, amounts, drafts, form, openEdit, pickType, ready, saveButton } from './support/transactionForm';

const PHONE = { width: 390, height: 844 };

test.describe('手機', () => {
  test.use({ viewport: PHONE, hasTouch: true, isMobile: true });

  test('用自己的數字鍵盤，不跳系統鍵盤，選分類就能存', async ({ authedPage: page }) => {
    await page.goto('/finance/budget');
    await ready(page);
    await page.getByRole('navigation', { name: '主導覽列' }).getByRole('button', { name: '記一筆' }).tap();
    await expect(amount(page)).toHaveAttribute('inputmode', 'none');
    const keys = form(page).getByRole('group', { name: '金額' });
    await expect(keys.getByRole('button', { name: '小數點' })).toHaveCount(0);
    for (const name of ['8', '5', '加', '3', '6', '刪除一個數字，長按全部清除', '5']) await keys.getByRole('button', { name, exact: true }).tap();
    await expect(amount(page)).toHaveValue('85 + 35');
    await expect(form(page).locator('output')).toHaveText('120');
    const tiles = page.locator('#transaction-categories .txf-tile');
    await expect(tiles).toHaveCount(10);
    await tiles.nth(1).tap();
    await expect(tiles.nth(1)).toHaveAttribute('aria-pressed', 'true');
    await saveButton(form(page)).tap();
    await expect(form(page)).toBeHidden();
    await expect(page).toHaveURL(/\/finance\/budget$/);
    expect(await amounts(page)).toEqual([120]);
  });

  test('九位數放得下，按系統的上一頁會關閉並保留內容', async ({ authedPage: page }) => {
    await page.goto('/finance/budget');
    await ready(page);
    await page.getByRole('navigation', { name: '主導覽列' }).getByRole('button', { name: '記一筆' }).tap();
    await amount(page).fill('123456789');
    await expect(amount(page)).toHaveValue('123,456,789');
    expect(await amount(page).evaluate((input: HTMLInputElement) => input.scrollWidth - input.clientWidth)).toBeLessThanOrEqual(0);
    await page.goBack();
    await expect(form(page)).toBeHidden();
    await expect(page).toHaveURL(/\/finance\/budget$/);
    expect(await drafts(page)).toBe(1);
  });

  test('從明細編輯時按上一頁，先問要不要放棄，繼續編輯後再按仍會問', async ({ authedPage: page, testUser }) => {
    await createE2ETransaction(testUser.id, { type: 'expense', amount: 260, note: '合成早餐' });
    await page.goto('/finance/transactions?period=all');
    const dialog = await openEdit(page, page.getByRole('listitem').filter({ hasText: '合成早餐' }).getByRole('button'));
    await amount(page).fill('280');
    const ask = page.getByRole('dialog', { name: '放棄這次的修改？' });
    await page.goBack();
    await ask.getByRole('button', { name: '繼續編輯' }).click();
    await expect(ask).toBeHidden();
    await expect(amount(page)).toHaveValue('280');
    await page.waitForTimeout(300); // 等瀏覽紀錄放回去
    await page.goBack();
    await ask.getByRole('button', { name: '放棄修改' }).click();
    await expect(dialog).toBeHidden();
    await expect(page.getByRole('dialog', { name: '交易明細' })).toBeVisible();
    expect(await amounts(page)).toEqual([260]);
  });

  test('編輯畫面有標題，可以改類型，也可以刪除', async ({ authedPage: page, testUser }) => {
    await createE2ETransaction(testUser.id, { type: 'expense', amount: 260, note: '合成早餐' });
    await createE2ETransaction(testUser.id, { type: 'expense', amount: 90, note: '合成午餐' });
    await page.goto('/finance/transactions?period=all');
    const row = page.getByRole('listitem').filter({ hasText: '合成早餐' }).getByRole('button');
    const dialog = await openEdit(page, row);
    await expect(dialog.getByText('編輯支出')).toBeVisible();
    await dialog.getByRole('combobox', { name: '類型' }).selectOption('income');
    await expect(dialog.getByText('編輯收入')).toBeVisible();

    const ask = page.getByRole('dialog', { name: '刪除這筆交易？' });
    const remove = dialog.getByRole('button', { name: '刪除這筆' });
    await remove.tap();
    // 寫的是帳上原本的內容。
    await expect(ask).toContainText('合成早餐');
    await expect(ask).toContainText('260');
    // 返回只收起這個視窗，改到一半的內容還在；再按返回才問要不要放棄。
    await page.goBack();
    await expect(ask).toBeHidden();
    await expect(dialog.getByText('編輯收入')).toBeVisible();
    await page.waitForTimeout(300); // 等瀏覽紀錄放回去
    await page.goBack();
    await page.getByRole('dialog', { name: '放棄這次的修改？' }).getByRole('button', { name: '繼續編輯' }).click();
    await page.waitForTimeout(300);

    await remove.tap();
    await ask.getByRole('button', { name: '取消' }).tap();
    expect(await amounts(page)).toEqual([90, 260]);
    await remove.tap();
    await ask.getByRole('button', { name: '刪除', exact: true }).tap();
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await expect(row).toHaveCount(0);
    expect(await amounts(page)).toEqual([90]);
    // 表單和明細的瀏覽紀錄都收回了，網址不會還指著刪掉的那一筆。
    await expect(page).toHaveURL((url) => url.pathname === '/finance/transactions' && !url.searchParams.has('tx'));
    expect(await page.evaluate(() => history.state?.uiSheet)).toBeUndefined();
  });

  for (const [width, height] of [[844, 390], [667, 375], [640, 360]]) {
    test(`橫放 ${width}×${height} 分左右兩欄，分類、數字鍵與存好都看得到`, async ({ authedPage: page }) => {
      await page.setViewportSize({ width, height });
      await page.goto('/finance/budget');
      await ready(page);
      await page.getByRole('navigation', { name: '主導覽列' }).getByRole('button', { name: '記一筆' }).tap();
      const tiles = page.locator('.txf-tile');
      await expect(tiles.nth(2)).toBeInViewport({ ratio: 1 });
      const box = async (target: Locator) => (await target.boundingBox())!;
      const keys = form(page).getByRole('group', { name: '金額' });
      // 左邊是帳戶、日期、備註與分類；金額在右邊、數字鍵的上面。
      const left = [page.locator('#transaction-account'), page.locator('#transaction-date'), page.locator('#transaction-note'), tiles.nth(2)];
      const edge = (await box(keys)).x;
      for (const target of left) {
        await expect(target).toBeInViewport({ ratio: 1 });
        const { x, width: size } = await box(target);
        expect(x + size).toBeLessThanOrEqual(edge);
      }
      for (const target of [amount(page), keys, saveButton(form(page))]) await expect(target).toBeInViewport({ ratio: 1 });
      const figure = await box(amount(page));
      expect(figure.x).toBeGreaterThanOrEqual(edge);
      expect(figure.y + figure.height).toBeLessThanOrEqual((await box(keys)).y);
      await keys.getByRole('button', { name: '8', exact: true }).tap();
      await tiles.nth(1).tap();
      await saveButton(form(page)).tap();
      await expect(form(page)).toBeHidden();
      expect(await amounts(page)).toEqual([8]);
    });
  }
});

test('手機的編輯畫面在字級 200% 時不會左右捲動，存好與刪除都按得到', async ({ playwright, authedPage, testUser, baseURL }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 260, note: '合成早餐' });
  // 瀏覽器的預設字級只能在啟動時設定。
  const browser = await playwright.chromium.launch({ args: ['--blink-settings=defaultFontSize=32'] });
  try {
    const context = await browser.newContext({ baseURL, viewport: PHONE, hasTouch: true, isMobile: true, storageState: await authedPage.context().storageState() });
    const page = await context.newPage();
    await page.goto('/finance/transactions?period=all');
    const dialog = await openEdit(page, page.getByRole('listitem').filter({ hasText: '合成早餐' }).getByRole('button'));
    expect(await page.evaluate(() => getComputedStyle(document.documentElement).fontSize)).toBe('32px');
    await expect(dialog.getByText('編輯支出')).toBeInViewport({ ratio: 1 });
    await expect(dialog.getByRole('button', { name: '刪除這筆' })).toBeInViewport({ ratio: 1 });
    expect(await page.locator('.txf-phone').evaluate((element) => element.scrollWidth - element.clientWidth)).toBe(0);
    // 標題維持一行，不會被擠成直的。
    expect(await dialog.getByText('編輯支出').evaluate((element) => element.getBoundingClientRect().height)).toBeLessThan(64);
    // 換到小手機和橫放，標題也不會壓到刪除鈕。
    for (const size of [{ width: 360, height: 640 }, { width: 844, height: 390 }, PHONE]) {
      await page.setViewportSize(size);
      await expect.poll(async () => {
        const [title, remove] = [await dialog.locator('.txf-title').boundingBox(), await dialog.getByRole('button', { name: '刪除這筆' }).boundingBox()];
        return title!.x + title!.width <= remove!.x + 0.5 && remove!.x + remove!.width <= size.width;
      }).toBe(true);
    }
    await amount(page).fill('280');
    await saveButton(dialog).tap();
    await expect(dialog).toBeHidden();
    expect(await amounts(authedPage)).toEqual([280]);
  } finally {
    await browser.close();
  }
});

for (const theme of ['light', 'dark'] as const) {
  for (const [label, size] of [['phone', PHONE], ['desktop', { width: 1440, height: 900 }]] as const) {
    test(`record form has no serious violations (${label}, ${theme})`, async ({ authedPage: page }, testInfo) => {
      await page.setViewportSize(size);
      await forceTheme(page, theme);
      await page.goto('/finance/budget?action=add');
      await expect(page.locator(label === 'phone' ? '.txf-tile' : '.txf-quick').first()).toBeVisible();
      await amount(page).fill('85+35');
      await saveButton(form(page)).click();
      await expect(form(page).getByRole('alert')).toBeVisible();
      await assertNoSeriousA11yViolations(page, testInfo, `quick-add-${label}-${theme}`);
      await pickType(form(page), '轉帳');
      await assertNoSeriousA11yViolations(page, testInfo, `quick-add-transfer-${label}-${theme}`);
    });
  }
}
