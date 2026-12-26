// tests/e2e/ai-tools.test.ts — AI 工具：連線、權限、中斷
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { forceTheme } from './support/theme';

interface Connection { clientId: string; clientName: string; allowCreate: boolean; allowUpdateNote: boolean }
const PAGE = '/settings/mcp', CONNECTIONS = '/api/user/mcp-oauth-connections', CREDENTIALS = '/api/user/mcp-credentials';
const connections = async (page: Page) => (await callApi<{ connections: Connection[] }>(page, 'GET', CONNECTIONS)).connections;

/** 用 AI 工具的權杖問一次，回傳狀態碼。不帶登入的 cookie。 */
const ask = (token: string) => fetch(`${process.env.E2E_BASE_URL}/api/mcp`, {
  method: 'POST', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream' },
  body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '1' } } }),
}).then(({ status }) => status);

/** 已經授權過的工具。測試的伺服器是正式模式又沒有 https，不能走授權頁，直接放進資料庫。 */
async function connect(userId: string, clientId: string, name: string) {
  const now = Date.now();
  await query('INSERT INTO mcp_oauth_connections (user_id, client_id, client_name, first_connected_at, last_used_at) VALUES ($1, $2, $3, $4, $4)', [userId, clientId, name, now]);
  await query(`INSERT INTO mcp_oauth_tokens (token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope, issued_at, expires_at)
    VALUES ($1, 'refresh', $1, $2, $3, $4, 'https://site.example/api/mcp', 'mcp:read', $5, $6)`, [`${userId}:${clientId}`, userId, clientId, name, now, now + 86_400_000]);
}
const revoked = async (userId: string, clientId: string) => (await query<{ done: boolean }>('SELECT revoked_at > 0 AS done FROM mcp_oauth_tokens WHERE user_id = $1 AND client_id = $2', [userId, clientId]))[0].done;

test('授權連線：預設只能看，權限真的存好，中斷後那個工具立刻不能讀', async ({ authedPage: page, testUser }) => {
  const mine = 'https://tool.example/oauth/client.json', other = 'other-client';
  await connect(testUser.id, mine, '測試助理');
  await connect(testUser.id, other, '另一個助理');
  await page.goto(PAGE);
  await expect(page.getByRole('textbox', { name: '連線位址' })).toHaveValue(`${new URL(page.url()).origin}/api/mcp`);
  const row = page.getByRole('button', { name: '測試助理' });
  await expect(row).toContainText('只能看');
  await row.click();
  const sheet = page.getByRole('dialog', { name: '測試助理' }), create = sheet.getByRole('switch', { name: '可以新增' }), note = sheet.getByRole('switch', { name: '可以改備註' });
  await expect(create).not.toBeChecked();
  await expect(note).not.toBeChecked();
  await create.click();
  await expect.poll(async () => (await connections(page)).find(({ clientName }) => clientName === '測試助理')).toMatchObject({ allowCreate: true, allowUpdateNote: false });
  await expect(create).toBeChecked();
  expect((await connections(page)).find(({ clientName }) => clientName === '另一個助理')).toMatchObject({ allowCreate: false });

  await sheet.getByRole('checkbox', { name: '查詢標籤' }).uncheck();
  await sheet.getByLabel('可以用多久').selectOption('30');
  await sheet.getByRole('button', { name: '儲存' }).click();
  await expect(sheet).toBeHidden();
  await expect(row).toContainText('可用的查詢工具 16');
  await row.click();
  await expect(sheet.getByRole('checkbox', { name: '查詢標籤' })).not.toBeChecked();
  await expect(sheet.getByLabel('可以用多久')).toHaveValue('keep');
  // 取消後再開同一條連線，不能沿用上次沒儲存的選項。
  await sheet.getByRole('checkbox', { name: '查詢標籤' }).check();
  await sheet.getByLabel('可以用多久').selectOption('365');
  await page.keyboard.press('Escape');
  await expect(sheet).toBeHidden();
  await row.click();
  await expect(sheet.getByRole('checkbox', { name: '查詢標籤' })).not.toBeChecked();
  await expect(sheet.getByRole('button', { name: '儲存' })).toHaveCount(0);
  await expect(sheet.getByLabel('可以用多久')).toHaveValue('keep');
  await expect(sheet.getByLabel('可以用多久').locator('option:checked')).not.toHaveText('不會到期');
  await sheet.getByRole('button', { name: '中斷' }).click();
  const confirm = page.getByRole('dialog', { name: '中斷這個 AI 工具？' });
  await expect(confirm).toContainText('測試助理');
  await expect(confirm.getByRole('button', { name: '取消' })).toBeFocused();
  expect(await revoked(testUser.id, mine)).toBe(false);
  await confirm.getByRole('button', { name: '中斷' }).click();
  await expect(page.getByText('已中斷「測試助理」')).toBeVisible();
  await expect(row).toHaveCount(0);
  await expect(page.getByRole('button', { name: '另一個助理' })).toBeVisible();
  expect(await revoked(testUser.id, mine)).toBe(true);
  expect(await revoked(testUser.id, other)).toBe(false);
});

test('打開時別處改了查詢和權限：畫面跟著變，只改自己動過的，不會把舊的存回去', async ({ authedPage: page, testUser }) => {
  const id = 'https://tool.example/oauth/client.json', url = `${CONNECTIONS}/${encodeURIComponent(id)}`;
  await connect(testUser.id, id, '測試助理');
  await page.goto(PAGE);
  await page.getByRole('button', { name: '測試助理' }).click();
  const sheet = page.getByRole('dialog', { name: '測試助理' }), create = sheet.getByRole('switch', { name: '可以新增' });
  await create.click();
  await expect.poll(async () => (await connections(page))[0].allowCreate).toBe(true);
  await expect(create).toBeChecked();

  // 在手機上改了，再回到這一頁。
  await callApi(page, 'PATCH', url, { readTools: ['list_accounts', 'list_budgets'], allowCreate: false, allowUpdateNote: true });
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await expect(sheet.getByRole('checkbox', { name: '查詢標籤' })).not.toBeChecked();
  await expect(sheet.getByRole('checkbox', { name: '查詢預算' })).toBeChecked();
  await expect(create).not.toBeChecked();
  await expect(sheet.getByRole('switch', { name: '可以改備註' })).toBeChecked();
  await expect(sheet.getByRole('button', { name: '儲存' })).toHaveCount(0);

  await sheet.getByRole('checkbox', { name: '查詢預算' }).uncheck();
  const sent = page.waitForRequest((request) => request.method() === 'PATCH');
  await sheet.getByRole('button', { name: '儲存' }).click();
  expect((await sent).postDataJSON()).toEqual({ readTools: ['list_accounts'] });
  await expect(sheet).toBeHidden();
});

test('權限沒有存好時開關回到原本的樣子；沒收到中斷的回應不會說已中斷', async ({ authedPage: page }) => {
  const clientId = 'https://tool.example/oauth/client.json';
  let linked = true;
  await page.route(`**${CONNECTIONS}`, (route) => route.fulfill({ json: { connections: linked ? [{ clientId, clientName: '測試助理', allowCreate: false, allowUpdateNote: false, firstConnectedAt: '2026-01-01T00:00:00Z', lastUsedAt: new Date().toISOString() }] : [] } }));
  const calls: string[] = [];
  await page.route(`**${CONNECTIONS}/**`, (route) => { calls.push(`${route.request().method()} ${new URL(route.request().url()).pathname}`); return route.abort(); });
  await page.goto(PAGE);
  await page.getByRole('button', { name: '測試助理' }).click();
  const sheet = page.getByRole('dialog', { name: '測試助理' });
  await sheet.getByRole('switch', { name: '可以改備註' }).click();
  await expect(sheet.getByRole('alert')).toBeVisible();
  await expect(sheet.getByRole('switch', { name: '可以改備註' })).not.toBeChecked();
  await sheet.getByRole('button', { name: '中斷' }).click();
  const confirm = page.getByRole('dialog', { name: '中斷這個 AI 工具？' });
  await confirm.getByRole('button', { name: '中斷' }).click();
  await expect(confirm.getByRole('alert')).toBeVisible();
  await expect(page.getByText('已中斷')).toHaveCount(0);
  // 其實已經中斷了，再試一次得到 404，也算完成。
  linked = false;
  await page.unroute(`**${CONNECTIONS}/**`);
  await confirm.getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByText('已中斷「測試助理」')).toBeVisible();
  await expect(page.getByText('還沒有連上任何工具')).toBeVisible();
  expect(calls).toEqual([`PATCH ${CONNECTIONS}/${encodeURIComponent(clientId)}`, `DELETE ${CONNECTIONS}/${encodeURIComponent(clientId)}`]);
});

test('個人憑證：建立後能用，撤銷後立刻不能用；舊網址直接看到連了哪些', async ({ authedPage: page, context }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.setViewportSize({ width: 390, height: 700 });
  await page.goto('/settings/mcp-connections');
  await expect(page.getByRole('heading', { name: '現在連了哪些' })).toBeInViewport();
  await page.getByText('進階：個人憑證').click();
  await page.getByRole('button', { name: '新增憑證' }).click();
  const form = page.getByRole('dialog', { name: '新增憑證' });
  await form.getByLabel('名稱').fill('桌機的工具');
  await form.getByLabel('可以用多久').selectOption({ label: '不會到期' });
  await form.getByRole('button', { name: '建立憑證' }).click();
  const once = page.getByRole('dialog', { name: '憑證建好了，現在就複製' }), token = await once.getByRole('textbox', { name: '個人憑證' }).inputValue();
  await once.getByRole('button', { name: /^複製：個人憑證/ }).click();
  await once.getByRole('button', { name: '存好了，關閉' }).click();
  expect(await ask(token)).toBe(200);
  expect((await callApi<{ credentials: unknown[] }>(page, 'GET', CREDENTIALS)).credentials).toMatchObject([{ name: '桌機的工具', allowCreate: false, allowUpdateNote: false, expiresAt: null }]);

  await page.getByRole('button', { name: '桌機的工具' }).click();
  await page.getByRole('dialog', { name: '桌機的工具' }).getByRole('button', { name: '撤銷' }).click();
  await page.getByRole('dialog', { name: '撤銷這組憑證？' }).getByRole('button', { name: '撤銷' }).click();
  await expect(page.getByText('還沒有連上任何工具')).toBeVisible();
  await expect(page.getByText('已經不能用的（1）')).toBeVisible();
  expect(await ask(token)).toBe(401);
});

for (const theme of ['light', 'dark'] as const) {
  test(`AI 工具的清單、權限、確認都沒有重大無障礙問題（${theme}）`, async ({ authedPage: page }, testInfo) => {
    await forceTheme(page, theme);
    await callApi(page, 'POST', CREDENTIALS, { name: '桌機的工具' });
    await page.goto(PAGE);
    await expect(page.getByRole('button', { name: '桌機的工具' })).toBeVisible();
    await page.getByText('進階：個人憑證').click();
    await assertNoSeriousA11yViolations(page, testInfo);
    await page.getByRole('button', { name: '桌機的工具' }).click();
    await expect(page.getByRole('switch', { name: '可以新增' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo);
    await page.getByRole('dialog').getByRole('button', { name: '撤銷' }).click();
    await expect(page.getByRole('dialog', { name: '撤銷這組憑證？' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo);
  });
}
