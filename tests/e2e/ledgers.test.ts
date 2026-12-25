import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { ledgerDataOwner, query } from './support/db';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { forceTheme } from './support/theme';

for (const theme of ['light', 'dark'] as const) {
  test(`ledger management has no serious accessibility violations (${theme})`, async ({ authedPage }, testInfo) => {
    await forceTheme(authedPage, theme);
    await authedPage.goto('/settings/ledgers');
    await expect(authedPage.getByRole('heading', { name: '我的帳本' })).toBeVisible();
    await assertNoSeriousA11yViolations(authedPage, testInfo, `ledgers-${theme}`);
  });
}

test('stale or revoked ledger selection resets safely to the current user personal ledger', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, { note: 'Personal after revoked selection' });
  await authedPage.addInitScript(() => {
    if (!window.sessionStorage.getItem('ledger-stale-test-initialized')) {
      window.localStorage.setItem('assetpilot.active-ledger-id', 'revoked-ledger');
      window.sessionStorage.setItem('ledger-stale-test-initialized', '1');
    }
  });
  await authedPage.goto('/finance/transactions');
  await expect(authedPage.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(`personal:${testUser.id}`);
  await expect(authedPage.getByText('Personal after revoked selection', { exact: true }).filter({ visible: true }).first()).toBeVisible();
});

test('creating an empty shared ledger keeps personal transactions private and switching restores them', async ({ authedPage, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 77, note: 'Private ledger fixture' });
  const name = `Family ${testUser.id}`;
  let ledgerId = '';
  try {
    await authedPage.goto('/settings/ledgers');
    await expect(authedPage.getByRole('heading', { name: '我的帳本' })).toBeVisible();
    await authedPage.getByRole('button', { name: '建立共用帳本' }).click();
    await authedPage.getByRole('textbox', { name: '帳本名稱' }).fill(name);
    await authedPage.getByRole('button', { name: '建立帳本', exact: true }).click();
    await expect(authedPage.getByRole('status').filter({ hasText: '共享帳本已建立。' })).toHaveText('共享帳本已建立。');
    ledgerId = (await authedPage.locator('[data-ledger]', { hasText: name }).filter({ hasText: '現在用這本' }).getAttribute('data-ledger')) ?? '';
    expect(ledgerId).not.toBe(`personal:${testUser.id}`);
    const activeLedger = authedPage.getByRole('combobox', { name: '目前帳本', exact: true });
    await authedPage.goto('/finance/transactions');
    await expect(activeLedger).toHaveValue(ledgerId);
    await expect(authedPage.getByText('Private ledger fixture', { exact: true })).toHaveCount(0);
    const response = await authedPage.request.get('/api/transactions', { headers: { 'x-ledger-id': ledgerId } });
    expect((await response.json()).total).toBe(0);
    await authedPage.getByRole('button', { name: '外觀與帳號' }).click();
    await authedPage.getByRole('button', { name: '收合側邊欄' }).click();
    await expect(activeLedger).toHaveValue(ledgerId);
    await activeLedger.selectOption(`personal:${testUser.id}`);
    await expect(authedPage).toHaveURL(/\/finance\/transactions/);
    await expect(authedPage.getByText('Private ledger fixture', { exact: true }).filter({ visible: true }).first()).toBeVisible();
  } finally {
    if (ledgerId) {
      const dataOwner = await ledgerDataOwner(ledgerId);
      if (dataOwner) {
        for (const table of ['accounts', 'categories', 'transactions', 'budgets', 'recurring']) {
          await query(`DELETE FROM ${table} WHERE user_id = $1`, [dataOwner]);
        }
      }
      await query('DELETE FROM financial_ledgers WHERE id = $1', [ledgerId]);
    }
  }
});
