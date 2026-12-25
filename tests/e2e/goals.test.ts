// tests/e2e/goals.test.ts — 存錢目標與貸款（issue #260）
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { forceTheme } from './support/theme';

test('user can create a savings goal and an amortization plan end-to-end', async ({ authedPage }) => {
  await authedPage.goto('/finance/goals');
  await expect(authedPage.getByRole('heading', { name: '存錢目標' })).toBeVisible();
  await expect(authedPage.getByRole('heading', { name: '貸款', exact: true })).toBeVisible();

  await authedPage.getByRole('button', { name: '新增目標' }).click();
  const goalDialog = authedPage.getByRole('dialog');
  await goalDialog.getByLabel('名稱').fill('E2E 旅遊基金');
  await goalDialog.getByLabel('目標金額').fill('100000');
  await goalDialog.getByLabel('什麼時候要存到').fill('2027-12-31');
  await goalDialog.getByRole('button', { name: '存好' }).click();

  await expect(goalDialog).toBeHidden();
  const goalCard = authedPage.locator('li').filter({ hasText: 'E2E 旅遊基金' }).first();
  await expect(goalCard).toBeVisible();
  await expect(goalCard.getByRole('progressbar')).toHaveAttribute('aria-valuenow', '0');

  await authedPage.getByRole('button', { name: '新增貸款' }).click();
  const planDialog = authedPage.getByRole('dialog');
  await planDialog.getByLabel('名稱').fill('E2E 信貸');
  await planDialog.getByLabel('借多少').fill('120000');
  await planDialog.getByLabel('年利率').fill('6');
  await planDialog.getByLabel('分幾期還').fill('12');
  await planDialog.getByLabel('第一次繳款日').fill('2026-11-01');
  await expect(planDialog.getByText('攤還試算')).toBeVisible();
  await expect(planDialog.getByText('10,328')).toBeVisible();
  await planDialog.getByRole('button', { name: '存好' }).click();

  await expect(planDialog).toBeHidden();
  const planCard = authedPage.locator('li').filter({ hasText: 'E2E 信貸' }).first();
  await expect(planCard).toBeVisible();
  await planCard.getByRole('button', { name: '還款表：E2E 信貸' }).click();
  const scheduleDialog = authedPage.getByRole('dialog');
  await expect(scheduleDialog.getByRole('table')).toBeVisible();
  await expect(scheduleDialog.getByRole('row')).toHaveCount(13);
});

test('試算看得到每月多存 3,000 會提早幾個月，而且不會改到目標', async ({ authedPage: page }) => {
  await page.clock.setFixedTime(new Date('2026-12-15T04:00:00Z'));
  const { id: accountId } = await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name: '旅遊基金', initialBalance: 10000, currency: 'TWD', category: 'bank' });
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/goals', { name: '日本旅遊', targetAmount: 70000, targetDate: '2027-06-30', accountId, categoryId: null });
  await query('UPDATE savings_goals SET start_date = $2 WHERE id = $1', [id, '2025-12-15']);
  await callApi(page, 'POST', '/api/transactions', { type: 'income', amount: 24000, currency: 'TWD', date: '2026-06-15', accountId });
  const writes: string[] = [];
  page.on('request', (request) => { if (request.method() !== 'GET' && /\/api\/goals/.test(request.url())) writes.push(request.url()); });

  await page.goto('/finance/goals');
  await page.getByRole('button', { name: '試算：日本旅遊' }).click();
  const dialog = page.getByRole('dialog'), result = dialog.locator('[data-trial]');
  await expect(dialog.getByLabel('金額')).toHaveValue('3,000');
  // 帳戶原有的 10,000 不算速度。一年存了 24,000，每月約 2,000，還差 36,000 要 18 個月；多存 3,000 只要 8 個月。
  await expect(result).toContainText('提早 10 個月存到');
  await dialog.getByText('每月少存').click();
  await expect(result).not.toContainText('提早');
  await dialog.getByText('24 個月').click();
  await expect(dialog).toContainText('72,000');
  expect(writes).toEqual([]);
});

test('刪除目標前說清楚是哪一筆，之後焦點不會不見', async ({ authedPage: page }) => {
  await callApi(page, 'POST', '/api/goals', { name: '換筆電', targetAmount: 60000, targetDate: '2028-06-30', accountId: null, categoryId: null });
  await page.goto('/finance/goals');
  await page.getByRole('button', { name: '編輯：換筆電' }).click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這個目標？' });
  await expect(confirm).toContainText('換筆電');
  await expect(confirm).toContainText('60,000');
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(page.getByText('還沒有存錢目標')).toBeVisible();
  await expect(page.getByRole('heading', { name: '存錢目標' })).toBeFocused();
});

for (const theme of ['light', 'dark'] as const) {
  test(`目標、還款表與試算沒有嚴重的無障礙問題（${theme}）`, async ({ authedPage: page }, testInfo) => {
    await callApi(page, 'POST', '/api/goals', { name: '換筆電', targetAmount: 60000, targetDate: '2028-06-30', accountId: null, categoryId: null });
    await callApi(page, 'POST', '/api/repayment-plans', { name: '信貸', principal: 120000, annualRatePercent: 6, periods: 12, startDate: '2026-11-01', accountId: null });
    await forceTheme(page, theme);
    await page.goto('/finance/goals');
    await expect(page.getByRole('heading', { name: '信貸' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo, `goals-${theme}`);
    for (const name of ['還款表：信貸', '試算：換筆電']) {
      await page.getByRole('button', { name }).click();
      await expect(page.getByRole('dialog')).toBeVisible();
      await page.waitForTimeout(400);
      await assertNoSeriousA11yViolations(page, testInfo, `goals-panel-${theme}`);
      await page.keyboard.press('Escape');
      await expect(page.getByRole('dialog')).toHaveCount(0);
    }
  });
}

test('目標和貸款在別的地方剛改過：並排給使用者選，刪除時用現在的內容再問一次', async ({ authedPage: page }) => {
  const goal = { name: '旅遊', targetAmount: 50000, targetDate: '2027-12-31', accountId: null, categoryId: null };
  const { id: goalId } = await callApi<{ id: string }>(page, 'POST', '/api/goals', goal);
  const plan = { name: '車貸', principal: 120000, annualRatePercent: 6, periods: 12, startDate: '2026-11-01', accountId: null };
  const { id: planId } = await callApi<{ id: string }>(page, 'POST', '/api/repayment-plans', plan);
  const goals = () => callApi<{ name: string; targetAmount: number }[]>(page, 'GET', '/api/goals');
  await page.goto('/finance/goals');
  const compare = page.getByRole('dialog', { name: '這筆剛才在別的地方改過' });

  await page.getByRole('button', { name: '編輯：旅遊' }).click();
  await page.getByLabel('目標金額').fill('80000');
  await callApi(page, 'PUT', `/api/goals/${goalId}`, { ...goal, targetAmount: 60000 });
  await page.getByRole('button', { name: '存好修改' }).click();
  await expect(compare.getByRole('row', { name: /目標金額/ })).toContainText(/60,000.*80,000/);
  await expect(compare.getByRole('row')).toHaveCount(3); // 標題、名稱、金額，一樣的不列
  expect((await goals())[0].targetAmount).toBe(60000);
  // 關掉就回到表單，自己改的還在。再存一次選「存我改的」。
  await page.keyboard.press('Escape');
  await expect(page.getByLabel('目標金額')).toHaveValue('80,000');
  await page.getByRole('button', { name: '再試一次' }).click();
  await compare.getByRole('button', { name: '存我改的' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  expect((await goals())[0].targetAmount).toBe(80000);

  await page.getByRole('button', { name: '編輯：車貸' }).click();
  await page.getByLabel('分幾期還').fill('24');
  await callApi(page, 'PUT', `/api/repayment-plans/${planId}`, { ...plan, annualRatePercent: 5 });
  await page.getByRole('button', { name: '存好修改' }).click();
  await compare.getByRole('button', { name: '改用現在的內容' }).click();
  await expect(page.getByLabel('年利率')).toHaveValue('5');
  await expect(page.getByLabel('分幾期還')).toHaveValue('12');

  await page.getByRole('button', { name: '刪除' }).click();
  await callApi(page, 'PUT', `/api/repayment-plans/${planId}`, { ...plan, name: '車貸（新）', principal: 90000 });
  const confirm = page.getByRole('dialog', { name: /刪除/ });
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(confirm.getByRole('alert')).toContainText('剛才在別的地方改過');
  await expect(confirm).toContainText('車貸（新）');
  await expect(confirm).toContainText('90,000');
  expect(await callApi<unknown[]>(page, 'GET', '/api/repayment-plans')).toHaveLength(1);
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  expect(await callApi<unknown[]>(page, 'GET', '/api/repayment-plans')).toHaveLength(0);
});
