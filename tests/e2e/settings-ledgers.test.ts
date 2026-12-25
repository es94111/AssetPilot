// tests/e2e/settings-ledgers.test.ts — 帳本與成員：邀請、權限、轉移、移除、離開，每一步都寫進資料庫
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import type { Page } from '@playwright/test';
import { test as base, expect } from './support/fixtures';
import { query } from './support/db';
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

async function invite(ledgerId: string, email: string, invitedBy: string, expiresIn: number) {
  const token = randomBytes(32).toString('hex');
  await query('INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)', [randomUUID(), ledgerId, email, 'viewer', createHash('sha256').update(token).digest('hex'), invitedBy, Date.now(), Date.now() + expiresIn]);
  return token;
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

test('等待中的邀請看得到期限，可以收回；過期的不列出來', async ({ authedPage: page, shared, testUser }) => {
  await invite(shared.id, 'aunt@example.com', testUser.id, 3 * 864e5);
  await invite(shared.id, 'late@example.com', testUser.id, -1000);
  await open(page, shared.id);
  const pending = page.getByRole('region', { name: '等對方加入' });
  await expect(pending).toContainText('aunt@example.com');
  await expect(pending).toContainText('到期');
  await expect(pending).not.toContainText('late@example.com');
  await pending.getByRole('button', { name: '收回給 aunt@example.com 的邀請' }).click();
  await dialog(page).getByRole('button', { name: '收回', exact: true }).click();
  await expect(pending).toContainText('沒有等待中的邀請');
  await expect.poll(async () => (await query('SELECT id FROM ledger_invitations WHERE ledger_id = $1 AND revoked_at > 0', [shared.id])).length).toBe(1);
});

test('信寄不出去時明說對方沒有收到，不留下邀請', async ({ authedPage: page, shared }) => {
  await page.route(`**/api/ledgers/${shared.id}/members`, (route) => route.request().method() === 'POST' ? route.fulfill({ status: 503, json: { error: '無法寄送邀請信，請檢查郵件服務設定' } }) : route.fallback());
  await open(page, shared.id);
  await page.getByRole('button', { name: '邀請成員' }).click();
  await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
  await expect(dialog(page).getByText('請寫對方的信箱')).toBeVisible();
  await dialog(page).getByRole('textbox', { name: '對方的電子郵件' }).fill('aunt@example.com');
  await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
  await expect(dialog(page).getByText('邀請信寄不出去，對方沒有收到')).toBeVisible();
  // 填好的內容還在，不用重打。
  await expect(dialog(page).getByRole('textbox', { name: '對方的電子郵件' })).toHaveValue('aunt@example.com');
});

test('從邀請信加入帳本；過期、寄給別人、已經加入的各自說明', async ({ authedPage: page, shared, testUser }) => {
  const [{ email }] = await query<{ email: string }>('SELECT email FROM users WHERE id = $1', [testUser.id]);
  const card = page.locator('[data-invite]');
  const visit = async (token: string) => { await page.goto(`/settings/ledgers?invite=${token}`); await expect(card).toHaveAttribute('data-invite', 'open'); await card.getByRole('button', { name: '加入帳本' }).click(); };

  await visit(await invite(shared.id, email, shared.other.id, 864e5));
  await expect(card).toHaveAttribute('data-invite', 'already');

  await query('DELETE FROM ledger_members WHERE ledger_id = $1 AND user_id = $2', [shared.id, testUser.id]);
  await visit(await invite(shared.id, email, shared.other.id, -1000));
  await expect(card).toContainText('請對方再寄一次邀請');
  await visit(await invite(shared.id, 'someone@example.com', shared.other.id, 864e5));
  await expect(card).toContainText(`你現在用 ${email} 登入`);

  await visit(await invite(shared.id, email, shared.other.id, 864e5));
  await expect(card).toHaveCount(0);
  await expect(page).toHaveURL(/\/settings\/ledgers$/);
  await expect(page.getByRole('combobox', { name: '目前帳本', exact: true })).toHaveValue(shared.id);
  await expect(page.locator('main')).toContainText('你只能看，不能新增或修改');

  await page.goto('/settings/ledgers?invite=abc');
  await expect(card).toHaveAttribute('data-invite', 'gone');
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
});
