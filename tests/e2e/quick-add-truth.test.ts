// tests/e2e/quick-add-truth.test.ts — 畫面說好了，帳上就要真的是那樣：重開、換識別碼、多分頁、別台改過、讀不到資料
import type { Page, Route } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { callApi } from './support/api';
import { expect, test } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { pickAnyCategory, pickType, saveButton } from './support/transactionForm';

const LIST = '/finance/transactions';
const form = (page: Page) => page.getByRole('dialog', { name: '記一筆' });
const editing = (page: Page) => page.getByRole('dialog', { name: '編輯交易' });
const amount = (page: Page) => page.locator('#transaction-amount');
const saved = (page: Page, text: RegExp) => page.getByRole('status').filter({ hasText: text });
const listRow = (page: Page, note: string) => page.locator('[data-tx]').filter({ hasText: note });
const ready = (page: Page) => expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/);
const suggestions = (page: Page) => page.getByRole('group', { name: '建議' }).getByRole('button').first();
const today = () => new Date(Date.now() + 8 * 3_600_000).toISOString().slice(0, 10);

type Row = { id: string; type: string; amount: number; note: string; accountId: string; updatedAt: number };
const booked = async (page: Page) => (await callApi<{ data: Row[] }>(page, 'GET', '/api/transactions?limit=500')).data;
const amounts = async (page: Page) => (await booked(page)).map((row) => Number(row.amount)).sort((a, b) => a - b);
const transfers = async (page: Page) => (await booked(page)).map((row) => `${row.type} ${row.accountId} ${Number(row.amount)}`).sort();
const newAccount = async (page: Page, name: string) => (await callApi<{ id: string }>(page, 'POST', '/api/accounts', { name, category: 'bank', currency: 'TWD', initialBalance: 0 })).id;

async function openForm(page: Page) {
  await ready(page);
  await page.keyboard.press('Alt+n');
  await expect(form(page)).toBeVisible();
  await expect(suggestions(page)).toBeVisible();
}

async function openEdit(page: Page, note: string) {
  await page.goto(LIST);
  await listRow(page, note).click();
  await page.getByRole('button', { name: '編輯這筆' }).click();
  await expect(editing(page)).toBeVisible();
}

/** 像另一台裝置一樣直接改伺服器上的那一筆。 */
async function changeElsewhere(page: Page, id: string, change: object) {
  const old = await callApi<any>(page, 'GET', `/api/transactions/${id}`);
  await callApi(page, 'PUT', `/api/transactions/${id}`, { type: old.type, date: old.date, amount: old.amount, currency: 'TWD', categoryId: old.categoryId ?? null, accountId: old.accountId ?? null, note: old.note, ...change });
}

/** 伺服器有做，但回應遺失。 */
const loseReply = async (route: Route) => { await route.fetch(); await route.fulfill({ status: 504, json: { error: 'gateway timeout' } }); };
const wifiPage = (route: Route) => route.fulfill({ status: 200, contentType: 'text/html', body: '<html>請先登入無線網路</html>' });

/* ───────── 每次打開都是新的一筆 ───────── */

for (const [name, reopen] of [
  ['快捷鍵', async (page: Page) => { await page.keyboard.press('Alt+n'); }],
  ['搜尋面板', async (page: Page) => {
    const search = page.getByRole('dialog', { name: '搜尋' }).getByRole('combobox');
    // 表單還在畫面上時 Ctrl+K 不會疊一層，手快的人會再按一次。
    await expect(async () => { await page.keyboard.press('Control+k'); await expect(search).toBeVisible({ timeout: 100 }); }).toPass({ intervals: [20] });
    await search.fill('記一筆');
    await page.keyboard.press('Enter');
  }],
] as const) {
  test(`存好後馬上用${name}再打開，連記三筆都在帳上，識別碼都不同`, async ({ authedPage: page }) => {
    const refs: string[] = [];
    page.on('request', (request) => { if (request.method() === 'POST' && request.url().endsWith('/api/transactions')) refs.push(request.postDataJSON().clientRef); });
    await page.goto('/dashboard');
    await openForm(page);
    for (const value of [11, 22, 33]) {
      if (value > 11) {
        await reopen(page);
        await expect(amount(page)).toBeVisible();
        await expect(amount(page)).toHaveValue('');
        await expect(suggestions(page)).toBeVisible();
      }
      await amount(page).fill(String(value));
      await page.keyboard.press('Alt+1');
      const reply = page.waitForResponse((response) => response.request().method() === 'POST' && response.url().endsWith('/api/transactions'));
      await page.keyboard.press('Enter');
      await reply;
      // 送出以前按快捷鍵不會打開第二張，等表單開始關閉就立刻再開。
      await page.waitForFunction(() => !document.querySelector('[data-slot="dialog-content"]:not([data-closed])'));
    }
    await expect(saved(page, /已記 \S+ 33・今天共 66/)).toBeVisible();
    expect(await amounts(page)).toEqual([11, 22, 33]);
    expect(new Set(refs).size).toBe(3);
  });
}

test('Ctrl+Enter 連按不會記兩次，連記三筆每一筆都在帳上', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await openForm(page);
  for (const [index, value] of ['41', '42', '43'].entries()) {
    await amount(page).fill(value);
    await page.keyboard.press('Alt+1');
    await page.keyboard.press('Control+Enter');
    await page.keyboard.press('Control+Enter'); // 手滑連按，第二下不能再送一筆
    await expect(form(page).getByText(new RegExp(`已記 .+ ${value}`))).toBeVisible();
    await expect(amount(page)).toHaveValue('');
    await expect(amount(page)).toBeFocused();
    expect(await amounts(page)).toHaveLength(index + 1);
  }
  expect(await amounts(page)).toEqual([41, 42, 43]);
});

/* ───────── 換識別碼的每一步中斷，都接得回來 ───────── */

for (const step of ['確認上次那一筆', '刪掉上次那一筆', '記新的轉帳'] as const) {
  test(`支出改成轉帳，在「${step}」時中斷，開新分頁接續再存，只有一組轉帳`, async ({ authedPage: page }) => {
    const [from, to] = [await newAccount(page, '甲'), await newAccount(page, '乙')];
    let reached = () => {};
    const stuck = new Promise<void>((resolve) => { reached = resolve; });
    let posts = 0;
    /** 伺服器做完了，瀏覽器卻一直等不到回應，之後分頁不見。 */
    const hang = async (route: Route) => { await route.fetch(); reached(); };
    await page.route('**/api/transactions', (route) => {
      if (route.request().method() !== 'POST') return route.fallback();
      posts += 1;
      if (posts === 1) return loseReply(route);
      return step === '確認上次那一筆' ? hang(route) : route.fallback();
    });
    await page.route('**/api/transactions/*', (route) => {
      const wanted = step === '刪掉上次那一筆' ? 'DELETE' : 'POST';
      if (step === '確認上次那一筆' || route.request().method() !== wanted) return route.fallback();
      return hang(route);
    });

    await page.goto('/dashboard');
    await openForm(page);
    await amount(page).fill('120');
    await pickAnyCategory(form(page));
    await saveButton(form(page)).click();
    await expect(form(page).getByText('gateway timeout')).toBeVisible();
    await pickType(form(page), '轉帳');
    await page.locator('#transaction-from').selectOption(from);
    await page.locator('#transaction-to').selectOption(to);
    await saveButton(form(page)).click();
    await stuck;

    const next = await page.context().newPage();
    await page.close();
    await next.goto('/dashboard');
    await openForm(next);
    await form(next).getByRole('button', { name: '接續' }).click();
    await expect(next.locator('#transaction-to')).toHaveValue(to);
    await saveButton(form(next)).click();
    await expect(form(next)).toBeHidden();
    expect(await transfers(next)).toEqual([`transfer_in ${to} 120`, `transfer_out ${from} 120`]);
  });
}

test('兩個分頁接續同一組轉帳，後存的換了轉入帳戶和金額，帳上是後存的那一組', async ({ authedPage: page }) => {
  const [from, to, other] = [await newAccount(page, '甲'), await newAccount(page, '乙'), await newAccount(page, '丙')];
  await page.goto('/dashboard');
  await openForm(page);
  await pickType(form(page), '轉帳');
  await amount(page).fill('120');
  await page.locator('#transaction-from').selectOption(from);
  await page.locator('#transaction-to').selectOption(to);
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeHidden();
  const second = await page.context().newPage();
  await second.goto('/dashboard');
  for (const tab of [page, second]) {
    await openForm(tab);
    await form(tab).getByRole('button', { name: '接續' }).click();
    await expect(amount(tab)).toHaveValue('120');
  }
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  await amount(second).fill('200');
  await second.locator('#transaction-to').selectOption(other);
  await saveButton(form(second)).click();
  await expect(form(second)).toBeHidden();
  expect(await transfers(second)).toEqual([`transfer_in ${other} 200`, `transfer_out ${from} 200`]);
});

/* ───────── 編輯：別的地方改過同一筆 ───────── */

test.describe('別的地方改過同一筆', () => {
  async function conflict(page: Page, userId: string) {
    const id = await createE2ETransaction(userId, { type: 'expense', amount: 100, date: today(), note: '午餐' });
    await openEdit(page, '午餐');
    await changeElsewhere(page, id, { amount: 300 });
    await page.locator('#transaction-note').fill('午餐便當');
    await saveButton(editing(page)).click();
    const box = page.getByRole('dialog', { name: '這筆剛才在別的地方改過' });
    await expect(box).toBeVisible();
    await expect(box.getByRole('row', { name: /金額/ })).toContainText(/300.*100/);
    await expect(box.getByRole('row', { name: /備註/ })).toContainText(/午餐.*午餐便當/);
    expect((await booked(page)).map((row) => [Number(row.amount), row.note])).toEqual([[300, '午餐']]);
    return box;
  }

  test('選「存我改的」就存自己的', async ({ authedPage: page, testUser }, testInfo) => {
    const box = await conflict(page, testUser.id);
    await assertNoSeriousA11yViolations(page, testInfo, 'edit-conflict');
    await box.getByRole('button', { name: '存我改的' }).click();
    await expect(editing(page)).toBeHidden();
    expect((await booked(page)).map((row) => [Number(row.amount), row.note])).toEqual([[100, '午餐便當']]);
  });

  test('選「改用現在的內容」就換成帳上的，再改再存不會又衝突', async ({ authedPage: page, testUser }) => {
    const box = await conflict(page, testUser.id);
    await box.getByRole('button', { name: '改用現在的內容' }).click();
    await expect(box).toHaveCount(0);
    await expect(amount(page)).toHaveValue('300');
    await expect(page.locator('#transaction-note')).toHaveValue('午餐');
    await page.locator('#transaction-note').fill('午餐便當');
    await saveButton(editing(page)).click();
    await expect(editing(page)).toBeHidden();
    expect((await booked(page)).map((row) => [Number(row.amount), row.note])).toEqual([[300, '午餐便當']]);
  });

  test('關掉比較的視窗，自己改的內容還在，帳上沒有動', async ({ authedPage: page, testUser }) => {
    const box = await conflict(page, testUser.id);
    await page.keyboard.press('Escape');
    await expect(box).toHaveCount(0);
    await expect(editing(page)).toBeVisible();
    await expect(page.locator('#transaction-note')).toHaveValue('午餐便當');
    expect(await amounts(page)).toEqual([300]);
  });

  test('是自己上次存好、只是沒收到回應時，再按存好就完成，不問', async ({ authedPage: page, testUser }) => {
    await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '午餐' });
    await openEdit(page, '午餐');
    let lost = false;
    await page.route('**/api/transactions/*', (route) => {
      if (route.request().method() !== 'PUT' || lost) return route.fallback();
      lost = true;
      return loseReply(route);
    });
    await amount(page).fill('150');
    await saveButton(editing(page)).click();
    await expect(editing(page).getByText('gateway timeout')).toBeVisible();
    await amount(page).fill('160'); // 又改了一次，仍然是自己的內容
    await saveButton(editing(page)).click();
    await expect(editing(page)).toBeHidden();
    expect(await amounts(page)).toEqual([160]);
    await expect(listRow(page, '午餐')).toContainText('160');
  });

  test('別的地方刪掉了，說清楚而且清單不再顯示它', async ({ authedPage: page, testUser }) => {
    const id = await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '午餐' });
    await openEdit(page, '午餐');
    await callApi(page, 'DELETE', `/api/transactions/${id}`);
    await amount(page).fill('150');
    await saveButton(editing(page)).click();
    await expect(editing(page).getByRole('alert')).toContainText('刪');
    await expect(saved(page, /已改好/)).toHaveCount(0);
    await expect(page.locator('[data-tx]')).toHaveCount(0);
  });
});

/* ───────── 讀不到、回應不對、斷線 ───────── */

test('讀不到分類時不能存，按「再試一次」讀到後，打好的內容還在而且能存', async ({ authedPage: page }) => {
  let broken = true;
  await page.route('**/api/categories**', (route) => (broken ? route.fulfill({ status: 500, json: { error: '伺服器忙碌' } }) : route.fallback()));
  await page.goto('/dashboard');
  await ready(page);
  await page.keyboard.press('Alt+n');
  await expect(form(page).getByRole('button', { name: '再試一次' })).toBeVisible();
  await amount(page).fill('77');
  await page.locator('#transaction-note').fill('早餐店');
  await saveButton(form(page)).click();
  await expect(form(page).getByRole('alert')).toContainText('現在還不能存');
  expect(await amounts(page)).toEqual([]);
  broken = false;
  await form(page).getByRole('button', { name: '再試一次' }).click();
  await expect(suggestions(page)).toBeVisible();
  await expect(amount(page)).toHaveValue('77');
  await expect(page.locator('#transaction-note')).toHaveValue('早餐店');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  expect(await amounts(page)).toEqual([77]);
});

test('公共 Wi-Fi 的登入頁擋住了儲存，連上後同一張表單再存，只有一筆', async ({ authedPage: page }) => {
  await page.route('**/api/transactions', (route) => (route.request().method() === 'POST' ? wifiPage(route) : route.fallback()));
  await page.goto('/dashboard');
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(form(page).getByRole('alert')).toContainText('Wi-Fi');
  await page.unroute('**/api/transactions');
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  expect(await amounts(page)).toEqual([120]);
});

test('公共 Wi-Fi 的登入頁擋住了修改，不能說已經改好', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '午餐' });
  await openEdit(page, '午餐');
  await page.route('**/api/transactions/*', (route) => (route.request().method() === 'PUT' ? wifiPage(route) : route.fallback()));
  await amount(page).fill('150');
  await saveButton(editing(page)).click();
  await expect(editing(page).getByRole('alert')).toContainText('Wi-Fi');
  await expect(saved(page, /已改好/)).toHaveCount(0);
  expect(await amounts(page)).toEqual([100]);
});

test('離線記的一筆，連上公共 Wi-Fi 時收到登入頁，仍留在佇列，真的連上才送出', async ({ authedPage: page, context, testUser }) => {
  await page.goto('/dashboard');
  await openForm(page);
  await context.setOffline(true);
  await amount(page).fill('64');
  await page.keyboard.press('Alt+1');
  await page.keyboard.press('Enter');
  await expect(page.getByText('已離線儲存')).toBeVisible();
  const queued = () => page.evaluate((id) => localStorage.getItem(`assetpilot.offlineQueue.${id}`) ?? '', testUser.id);
  let answered = 0;
  await page.route('**/api/transactions', async (route) => { if (route.request().method() !== 'POST') return route.fallback(); await wifiPage(route); answered += 1; });
  await context.setOffline(false);
  await expect.poll(() => answered).toBeGreaterThan(0);
  await expect.poll(queued).toContain('Wi-Fi');
  expect(await amounts(page)).toEqual([]);
  await page.unroute('**/api/transactions');
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await expect.poll(() => amounts(page)).toEqual([64]);
  await expect.poll(queued).not.toContain('payload');
});

test('修改時斷線，說明還沒改好、內容留著，連線後再存', async ({ authedPage: page, context, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '午餐' });
  await openEdit(page, '午餐');
  await context.setOffline(true);
  await amount(page).fill('150');
  await saveButton(editing(page)).click();
  await expect(editing(page).getByRole('alert')).toHaveText(/[一-鿿]/);
  await expect(editing(page).getByRole('alert')).not.toContainText('Failed to fetch');
  await context.setOffline(false);
  await saveButton(editing(page)).click();
  await expect(editing(page)).toBeHidden();
  expect(await amounts(page)).toEqual([150]);
});

/* ───────── 儲存中 ───────── */

test('儲存中所有欄位與類型都鎖住並報讀，失敗後恢復，游標回到原來的位置', async ({ authedPage: page }) => {
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    await held;
    await route.fulfill({ status: 422, json: { error: '內容不對' } });
  });
  await page.goto('/dashboard');
  await openForm(page);
  await amount(page).fill('120');
  await pickAnyCategory(form(page));
  await page.locator('#transaction-note').fill('咖啡');
  await page.keyboard.press('Enter');
  await expect(form(page).getByRole('status').filter({ hasText: '儲存中' })).toHaveCount(1);
  await expect(form(page).locator('form')).toHaveAttribute('aria-busy', 'true');
  const open = await form(page).locator('input, select, textarea, button').evaluateAll((all) => all.filter((element) => element.closest('form') && !element.matches(':disabled')).map((element) => element.outerHTML.slice(0, 90)));
  expect(open).toEqual([]);
  // 打字、換類型的快捷鍵、Esc 都不能動到正在送出的內容。
  await page.keyboard.type('9');
  await page.keyboard.press('Alt+2');
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeVisible();
  await expect(amount(page)).toHaveValue('120');
  release();
  await expect(form(page).getByRole('alert')).toContainText('內容不對');
  await expect(amount(page)).toBeEnabled();
  await expect(page.locator('#transaction-note')).toBeFocused();
  await expect(page.locator('#transaction-note')).toHaveValue('咖啡');
  await expect(form(page).locator('form')).not.toHaveAttribute('aria-busy', 'true');
});

/* ───────── 照片 ───────── */

test('編輯時拿掉的照片沒刪成，要說照片還在', async ({ authedPage: page, testUser }) => {
  const id = await createE2ETransaction(testUser.id, { type: 'expense', amount: 100, date: today(), note: '收據' });
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
  await page.goto(LIST);
  await listRow(page, '收據').click();
  const photos = page.getByRole('region', { name: '照片' });
  await photos.locator('input[type=file]').setInputFiles({ name: 'receipt.png', mimeType: 'image/png', buffer: png });
  await expect(photos.getByRole('button', { name: '看第 1 張照片' })).toBeVisible();
  await page.route('**/attachments/*', (route) => (route.request().method() === 'DELETE' ? route.fulfill({ status: 500, json: { error: '忙碌' } }) : route.fallback()));
  await page.getByRole('button', { name: '編輯這筆' }).click();
  await editing(page).getByRole('button', { name: '照片 1' }).click();
  await editing(page).getByRole('listitem').getByRole('button', { name: '移除照片' }).click();
  await saveButton(editing(page)).click();
  await expect(editing(page)).toBeHidden();
  await expect(page.getByText(/1 張照片.*沒有刪/)).toBeVisible();
  expect((await callApi<{ attachments: unknown[] }>(page, 'GET', `/api/transactions/${id}`)).attachments).toHaveLength(1);
});

/* ───────── 清單和表單共用同一份帳戶、分類、標籤 ───────── */

test('交易頁載入時帳戶、分類、標籤各只讀一次，打開記一筆也只更新一次', async ({ authedPage: page }) => {
  const paths = ['/api/accounts', '/api/categories', '/api/tags'];
  const reads: string[] = [];
  page.on('request', (request) => { const { pathname } = new URL(request.url()); if (request.method() === 'GET' && paths.includes(pathname)) reads.push(pathname); });
  await page.goto(LIST);
  await ready(page);
  await expect.poll(() => [...new Set(reads)].sort()).toEqual(paths);
  await page.waitForLoadState('networkidle');
  expect([...reads].sort()).toEqual(paths);
  // 打開時會更新一次，仍然各只有一次。
  reads.length = 0;
  await openForm(page);
  await page.waitForLoadState('networkidle');
  expect([...reads].sort()).toEqual(paths);
});
