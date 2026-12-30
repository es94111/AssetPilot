// tests/e2e/settings-ledgers.test.ts — 帳本與成員：邀請、權限、轉移、移除、離開，每一步都寫進資料庫
import { randomUUID } from 'node:crypto';
import type { Page } from '@playwright/test';
import { test as base, expect } from './support/fixtures';
import { query } from './support/db';
import { DAY, invite } from './support/invites';
import { createE2ETestUser, deleteE2ETestUser, type E2ETestUser } from './support/testUser';

type Role = 'owner' | 'editor' | 'viewer';
/** 一本有兩個人的帳本：登入的人是 mine，另一個人是 theirs。 */
type Shared = { id: string; name: string; other: E2ETestUser; roles: () => Promise<Record<string, string>> };

const test = base.extend<{ mine: Role; theirs: Role; shared: Shared }>({
  mine: ['owner', { option: true }],
  theirs: ['editor', { option: true }],
  shared: async ({ testUser, mine, theirs }, use) => {
    const other = await createE2ETestUser({ displayName: '小華' });
    const id = randomUUID(), name = `我們家 ${id.slice(0, 6)}`, now = Date.now();
    await query('INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ($1, $2, $3, $4, 1, $5, $5)', [id, name, mine === 'owner' ? testUser.id : other.id, `ledger-${id}`, now]);
    await query('INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ($1, $2, $3, $6), ($1, $4, $5, $6)', [id, testUser.id, mine, other.id, theirs, now]);
    await use({ id, name, other, roles: async () => Object.fromEntries((await query<{ user_id: string; role: string }>('SELECT user_id, role FROM ledger_members WHERE ledger_id = $1', [id])).map((row) => [row.user_id === testUser.id ? 'me' : 'other', row.role])) });
    await query('DELETE FROM financial_ledgers WHERE id = $1', [id]);
    await deleteE2ETestUser(other.id);
  },
});

const row = (page: Page, id: string) => page.locator(`[data-ledger="${id}"]`).getByRole('button');
const members = (page: Page) => page.getByRole('region', { name: '成員', exact: true });
const dialog = (page: Page) => page.getByRole('dialog');

async function open(page: Page, id: string) {
  await page.goto('/settings/ledgers');
  await row(page, id).click();
  await expect(page.locator(`[data-ledger-detail="${id}"]`)).toBeVisible();
}

test.beforeEach(({ authedPage: page }) => {
  page.on('dialog', (box) => { if (box.type() !== 'beforeunload') throw new Error(`瀏覽器視窗：${box.message()}`); });
});

test('只是看另一本帳，不會換掉現在記帳用的那一本', async ({ authedPage: page, shared }) => {
  await open(page, shared.id);
  const active = page.getByRole('combobox', { name: '目前帳本', exact: true });
  await expect(active).not.toHaveValue(shared.id);
  await page.getByRole('button', { name: '改用這本記帳' }).click();
  await expect(active).toHaveValue(shared.id);
  await expect(row(page, shared.id)).toContainText('現在用這本');
});

test('擁有者改權限、移除成員，移除前寫清楚影響', async ({ authedPage: page, shared }) => {
  await open(page, shared.id);
  await members(page).getByRole('button', { name: /^小華/ }).click();
  await dialog(page).getByRole('radio', { name: /^只能看/ }).check();
  await dialog(page).getByRole('button', { name: '存好權限' }).click();
  await expect(dialog(page)).toHaveCount(0);
  await expect.poll(shared.roles).toEqual({ me: 'owner', other: 'viewer' });
  await expect(members(page).getByRole('button', { name: /^小華/ })).toContainText('只能看');
  await expect(page.getByRole('region', { name: '操作紀錄' })).toContainText('把「小華」改成只能看');

  await members(page).getByRole('button', { name: /^小華/ }).click();
  await dialog(page).getByRole('button', { name: '移除', exact: true }).click();
  await expect(dialog(page)).toContainText('對方記過的帳會留在這本帳裡');
  await expect(dialog(page).getByRole('button', { name: '先不要' })).toBeFocused();
  await dialog(page).getByRole('button', { name: '移除', exact: true }).click();
  await expect.poll(shared.roles).toEqual({ me: 'owner' });
  await expect(members(page)).not.toContainText('小華');
  await expect(page.getByText('只有你一個人，不能直接離開')).toBeVisible();
  await expect(page.getByRole('button', { name: '刪除帳本' })).toBeVisible();
});

test('把帳本交給別人之後，自己變成可編輯，也能離開', async ({ authedPage: page, shared }) => {
  await open(page, shared.id);
  await page.getByRole('button', { name: '改用這本記帳' }).click();
  await expect(row(page, shared.id)).toContainText('現在用這本');
  await members(page).getByRole('button', { name: /^小華/ }).click();
  await dialog(page).getByRole('button', { name: '把帳本交給這個人' }).click();
  await expect(dialog(page)).toContainText('你會變成「可編輯」');
  await dialog(page).getByRole('button', { name: '交給這個人' }).click();
  await expect.poll(shared.roles).toEqual({ me: 'editor', other: 'owner' });
  await expect(page.getByRole('region', { name: '操作紀錄' })).toHaveCount(0);

  await page.getByRole('button', { name: '離開帳本' }).click();
  await expect(dialog(page)).toContainText('接下來會換回你的個人帳本');
  await dialog(page).getByRole('button', { name: '離開帳本' }).click();
  await expect.poll(shared.roles).toEqual({ other: 'owner' });
  await expect(row(page, shared.id)).toHaveCount(0);
  await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(/^personal:/);
});

test('等待中的邀請看得到期限，可以收回；收回之後對方的連結馬上失效', async ({ authedPage: page, shared, testUser }) => {
  const { id } = await invite({ ledger: shared, from: testUser, to: 'aunt@example.com', expiresIn: 3 * DAY });
  await open(page, shared.id);
  const pending = page.getByRole('region', { name: '等對方加入' });
  await expect(pending).toContainText('aunt@example.com');
  await expect(pending).toContainText('到期');
  await pending.getByRole('button', { name: '收回給 aunt@example.com 的邀請' }).click();
  await expect(dialog(page)).toContainText('信裡的連結馬上失效');
  await dialog(page).getByRole('button', { name: '收回', exact: true }).click();
  await expect(pending).toContainText('沒有等待中的邀請');
  await expect.poll(async () => (await query('SELECT id FROM ledger_invitations WHERE id = $1 AND revoked_at > 0', [id])).length).toBe(1);
});

test.describe('不是擁有者', () => {
  test.use({ mine: 'viewer', theirs: 'owner' });
  test('只能看的人看得到成員與權限，沒有管理的按鈕', async ({ authedPage: page, shared }) => {
    await open(page, shared.id);
    await expect(members(page)).toContainText('小華');
    await expect(members(page).getByRole('button')).toHaveCount(0);
    for (const name of ['等對方加入', '操作紀錄']) await expect(page.getByRole('region', { name })).toHaveCount(0);
    await expect(page.getByRole('button', { name: '離開帳本' })).toBeVisible();
  });

  test('從邀請信加入帳本，直接到那本帳的首頁；同一個連結再點一次，打開的還是那一本', async ({ authedPage: page, shared, testUser }) => {
    await query('DELETE FROM ledger_members WHERE ledger_id = $1 AND user_id = $2', [shared.id, testUser.id]);
    const { token } = await invite({ ledger: shared, from: shared.other, to: testUser.email, role: 'viewer' });
    const card = page.locator('[data-invite]'), active = page.getByRole('combobox', { name: '目前帳本', exact: true });
    await page.goto(`/settings/ledgers?invite=${token}`);
    await expect(card).toHaveAttribute('data-invite', 'offer');
    await card.getByRole('button', { name: '加入帳本' }).click();
    await expect(page).toHaveURL(/\/dashboard$/);
    await expect(active).toHaveValue(shared.id);
    await expect(card).toContainText(`你加入「${shared.name}」了`);
    await expect.poll(shared.roles).toMatchObject({ me: 'viewer' });

    // 換回個人帳本以後又點同一封信：不是錯誤，也不會重複加入。
    await card.getByRole('button', { name: '換到個人帳本' }).click();
    await expect(active).toHaveValue(/^personal:/);
    await page.goto(`/settings/ledgers?invite=${token}`);
    await expect(card).toHaveAttribute('data-invite', 'already');
    await card.getByRole('button', { name: '打開這本帳' }).click();
    await expect(page).toHaveURL(/\/dashboard$/);
    await expect(active).toHaveValue(shared.id);
  });
});
