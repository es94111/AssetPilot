// tests/e2e/api-integration.test.ts — API 權杖與 Webhook
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { forceTheme } from './support/theme';

interface Token { id: string; name: string; status: string; scopes: string[]; expiresAt: string | null }
interface Hook { id: string; url: string; events: string[]; active: boolean }
const PAGE = '/settings/api-integration', TOKENS = '/api/user/api-tokens', HOOKS = '/api/user/webhooks';

test('權杖：只顯示一次，複製到才能關；真的能用，撤銷後立刻不能用', async ({ authedPage: page, context }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.goto(PAGE);
  await expect(page.getByText('只想記帳的話用不到')).toBeVisible();
  await page.getByRole('button', { name: '新增權杖' }).click();
  const form = page.getByRole('dialog', { name: '新增權杖' });
  await form.getByRole('button', { name: '建立權杖' }).click();
  await expect(form.getByText('請輸入名稱')).toBeVisible();
  await form.getByLabel('名稱').fill('家裡的自動化');
  await form.getByLabel('可以用多久').selectOption({ label: '30 天' });
  await form.getByRole('button', { name: '建立權杖' }).click();

  const once = page.getByRole('dialog', { name: '權杖建好了，現在就複製' });
  const secret = await once.getByRole('textbox', { name: 'API 權杖' }).inputValue(), close = once.getByRole('button', { name: '存好了，關閉' });
  expect(secret.length).toBeGreaterThan(20);
  await expect(close).toBeDisabled();
  await page.keyboard.press('Escape');
  await expect(once).toBeVisible();
  await once.getByRole('button', { name: /^複製/ }).click();
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(secret);
  await close.click();
  await expect(once).toBeHidden();
  await expect(page.locator('body')).not.toContainText(secret);

  const { tokens: [made] } = await callApi<{ tokens: Token[] }>(page, 'GET', TOKENS);
  expect(made).toMatchObject({ name: '家裡的自動化', status: 'active' });
  expect(Math.round((Date.parse(made.expiresAt!) - Date.now()) / 86_400_000)).toBe(30);
  await page.getByRole('button', { name: '家裡的自動化' }).click();
  await page.getByRole('dialog', { name: '家裡的自動化' }).getByRole('button', { name: '編輯' }).click();
  const edit = page.getByRole('dialog', { name: /編輯.*家裡的自動化/ });
  const unchecked = edit.getByRole('checkbox', { checked: false }).first();
  await unchecked.check();
  await edit.getByLabel('可以用多久').selectOption('365');
  await edit.getByRole('button', { name: '儲存' }).click();
  await expect(edit).toBeHidden();
  const { tokens: [updated] } = await callApi<{ tokens: Token[] }>(page, 'GET', TOKENS);
  expect(updated.id).toBe(made.id);
  expect(updated.scopes).toHaveLength(made.scopes.length + 1);
  expect(Math.round((Date.parse(updated.expiresAt!) - Date.now()) / 86_400_000)).toBe(365);
  await page.getByRole('button', { name: '家裡的自動化' }).click();
  await page.getByRole('dialog', { name: '家裡的自動化' }).getByRole('button', { name: '撤銷' }).click();
  const confirm = page.getByRole('dialog', { name: '撤銷這個權杖？' });
  await expect(confirm).toContainText('家裡的自動化');
  await expect(confirm.getByRole('button', { name: '取消' })).toBeFocused();
  await confirm.getByRole('button', { name: '撤銷' }).click();
  await expect(page.getByText('還沒有權杖')).toBeVisible();
  await expect(page.getByText('已經不能用的（1）')).toBeVisible();
  expect((await callApi<{ tokens: Token[] }>(page, 'GET', TOKENS)).tokens).toMatchObject([{ status: 'revoked' }]);
});

test('建立時沒收到回應：再試一次會先作廢看不到內容的那個，只留一個有效的', async ({ authedPage: page }) => {
  await page.goto(PAGE);
  await page.getByRole('button', { name: '新增權杖' }).click();
  const form = page.getByRole('dialog', { name: '新增權杖' });
  let lost = false;
  await page.route(`**${TOKENS}`, async (route) => {
    if (route.request().method() !== 'POST' || lost) return route.fallback();
    lost = true;
    await route.fetch();
    return route.abort();
  });
  await form.getByLabel('名稱').fill('只要一個');
  await form.getByRole('button', { name: '建立權杖' }).click();
  await expect(form.getByRole('alert')).toContainText('看不到這次的內容');
  await expect(form.getByLabel('名稱')).toHaveValue('只要一個');
  await form.getByRole('button', { name: '再試一次' }).click();
  await expect(page.getByRole('dialog', { name: '權杖建好了，現在就複製' })).toBeVisible();
  const { tokens } = await callApi<{ tokens: Token[] }>(page, 'GET', TOKENS);
  expect(tokens.filter(({ status }) => status === 'active')).toHaveLength(1);
});

test('Webhook：新增、看沒送到的原因、停用、改事件、刪除', async ({ authedPage: page, testUser, context }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  const list = async () => (await callApi<{ subscriptions: Hook[] }>(page, 'GET', HOOKS)).subscriptions;
  await page.goto(PAGE);
  await page.getByRole('button', { name: '新增 Webhook' }).click();
  const form = page.getByRole('dialog', { name: '新增 Webhook' });
  await form.getByLabel('通知到哪個網址').fill('http://hook.example/in');
  await form.getByRole('button', { name: '建立 Webhook' }).click();
  await expect(form.getByText('網址要用 https:// 開頭').last()).toBeVisible();
  // 真的伺服器會先查網址是不是公開的，測試不連外網，所以填一個公開的位址。
  await form.getByLabel('通知到哪個網址').fill('https://93.184.215.14/in');
  await form.getByRole('checkbox', { name: '刪除交易時' }).uncheck();
  await form.getByRole('button', { name: '建立 Webhook' }).click();
  const once = page.getByRole('dialog', { name: 'Webhook 建好了，現在就複製密鑰' });
  await expect(once.getByText('怎麼確認是 AssetPilot 送的')).toBeVisible();
  await once.getByRole('button', { name: /^複製/ }).click();
  await once.getByRole('button', { name: '存好了，關閉' }).click();
  const [hook] = await list();
  expect(hook).toMatchObject({ url: 'https://93.184.215.14/in', active: true, events: ['transaction.created', 'transaction.updated'] });

  await page.route(`**${HOOKS}/deliveries?**`, (route) => route.fulfill({ json: { deliveries: [
    { id: 'd1', subscriptionId: hook.id, eventType: 'transaction.created', status: 'failed', attempts: 5, lastStatusCode: 404, lastError: 'HTTP 404', createdAt: '2026-01-05T01:00:00Z', updatedAt: '2026-01-05T02:00:00Z', deliveredAt: null },
    { id: 'd2', subscriptionId: hook.id, eventType: 'transaction.updated', status: 'success', attempts: 1, lastStatusCode: 200, lastError: '', createdAt: '2026-01-04T01:00:00Z', updatedAt: '2026-01-04T01:00:01Z', deliveredAt: '2026-01-04T01:00:01Z' },
  ] } }));
  await page.getByRole('button', { name: '93.184.215.14/in' }).click();
  const sheet = page.getByRole('dialog', { name: '93.184.215.14/in' });
  await expect(sheet.getByRole('listitem').first()).toContainText('對方說沒有這個網址（HTTP 404）');
  await expect(sheet.getByRole('listitem').first()).toContainText('試了 5 次');
  await expect(sheet.getByRole('listitem').last()).toContainText('送到了');
  await sheet.getByRole('switch', { name: '送出通知' }).click();
  await expect.poll(async () => (await list())[0].active).toBe(false);
  await expect(sheet.getByRole('switch', { name: '送出通知' })).not.toBeChecked();
  await sheet.getByRole('button', { name: '編輯' }).click();
  const edit = page.getByRole('dialog', { name: '編輯 Webhook' });
  await edit.getByRole('checkbox', { name: '修改交易時' }).uncheck();
  await edit.getByRole('button', { name: '存好修改' }).click();
  await expect(edit).toBeHidden();
  expect((await list())[0]).toMatchObject({ active: false, events: ['transaction.created'] });

  await expect(page.getByRole('button', { name: '93.184.215.14/in' })).toContainText('已停用');
  await page.getByRole('button', { name: '93.184.215.14/in' }).click();
  await sheet.getByRole('button', { name: '刪除' }).click();
  await page.getByRole('dialog', { name: '刪除這個 Webhook？' }).getByRole('button', { name: '刪除' }).click();
  await expect(page.getByText('還沒有 Webhook')).toBeVisible();
  expect(await list()).toEqual([]);
  expect(await query('SELECT id FROM webhook_deliveries WHERE user_id = $1', [testUser.id])).toHaveLength(0);
});

test('修改 Webhook 只送改過的欄位，不會蓋掉別處剛改的；沒改就不送', async ({ authedPage: page }) => {
  await callApi(page, 'POST', HOOKS, { url: 'https://93.184.215.14/in', events: ['transaction.created', 'transaction.updated'] });
  const list = async () => (await callApi<{ subscriptions: Hook[] }>(page, 'GET', HOOKS)).subscriptions;
  const [hook] = await list();
  const sent: unknown[] = [];
  page.on('request', (request) => { if (request.method() === 'PATCH') sent.push(request.postDataJSON()); });
  const edit = page.getByRole('dialog', { name: '編輯 Webhook' }), save = edit.getByRole('button', { name: '存好修改' });
  const open = async (name: string) => {
    await page.getByRole('button', { name }).click();
    await page.getByRole('dialog', { name }).getByRole('button', { name: '編輯' }).click();
  };
  await page.goto(PAGE);
  await open('93.184.215.14/in');
  await save.click();
  await expect(edit).toBeHidden();
  expect(sent).toEqual([]);

  await open('93.184.215.14/in');
  await callApi(page, 'PATCH', `${HOOKS}/${hook.id}`, { events: ['transaction.deleted'] });
  sent.length = 0;
  await edit.getByLabel('通知到哪個網址').fill('https://93.184.215.14/new');
  await save.click();
  await expect(edit).toBeHidden();
  expect(sent).toEqual([{ url: 'https://93.184.215.14/new' }]);
  expect(await list()).toMatchObject([{ url: 'https://93.184.215.14/new', events: ['transaction.deleted'] }]);

  // 開關停用以後，在別處又打開，這裡要看得出來。
  await page.getByRole('button', { name: '93.184.215.14/new' }).click();
  const active = page.getByRole('dialog', { name: '93.184.215.14/new' }).getByRole('switch', { name: '送出通知' });
  await active.click();
  await expect.poll(async () => (await list())[0].active).toBe(false);
  await expect(active).not.toBeChecked();
  await callApi(page, 'PATCH', `${HOOKS}/${hook.id}`, { active: true });
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await expect(active).toBeChecked();
});

for (const theme of ['light', 'dark'] as const) {
  test(`權杖與 Webhook 的清單、表單、內容都沒有重大無障礙問題（${theme}）`, async ({ authedPage: page }, testInfo) => {
    await forceTheme(page, theme);
    await callApi(page, 'POST', TOKENS, { name: '家裡的自動化', scopes: ['transactions:read'], expiresAt: new Date(Date.now() + 3 * 86_400_000).toISOString() });
    await page.route(`**${HOOKS}`, (route) => route.fulfill({ json: { subscriptions: [{ id: 'h', url: 'https://hook.example/in', events: ['transaction.created'], active: true, secretPrefix: 'whsec', createdAt: '2026-01-01T00:00:00Z', updatedAt: '2026-01-01T00:00:00Z', lastSuccessAt: null, lastFailureAt: '2026-01-02T00:00:00Z' }] } }));
    await page.route(`**${HOOKS}/deliveries?**`, (route) => route.fulfill({ json: { deliveries: [{ id: 'd', subscriptionId: 'h', eventType: 'transaction.created', status: 'pending', attempts: 2, lastStatusCode: null, lastError: 'dial tcp: connection refused', createdAt: '2026-01-02T00:00:00Z', updatedAt: '2026-01-02T00:00:00Z', deliveredAt: null }] } }));
    await page.goto(PAGE);
    await expect(page.getByRole('button', { name: '家裡的自動化' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'hook.example/in' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo);
    await page.getByRole('button', { name: 'hook.example/in' }).click();
    await expect(page.getByText('連不上對方的伺服器')).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo);
    await page.keyboard.press('Escape');
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await page.getByRole('button', { name: '新增權杖' }).click();
    await expect(page.getByRole('dialog', { name: '新增權杖' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo);
  });
}
