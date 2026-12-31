// tests/e2e/transactions-list.test.ts — 交易清單：篩選與網址、明細面板、鍵盤、離線、匯出
import { readFile } from 'node:fs/promises';
import type { Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query } from './support/db';
import { expect, test } from './support/fixtures';
import { createE2EExpenseCategory, createE2ETransaction } from './support/testUser';
import { pickAnyCategory, saveButton } from './support/transactionForm';
import { addTransfer, ALL, LIST, panel, row } from './support/transactionList';

const param = (page: Page, name: string) => new URL(page.url()).searchParams.get(name);
const chips = (page: Page) => page.getByRole('main').getByRole('button', { name: /^移除篩選/ });

async function addTag(userId: string, name: string) {
  const id = `e2e-tag-${userId}-${name}`;
  await query('INSERT INTO transaction_tags (id, user_id, name, name_key, color, created_at, updated_at) VALUES ($1, $2, $3, $3, $4, 1, 1)', [id, userId, name, '#3b82f6']);
  return id;
}

test('每個條件都能單獨拿掉，合計算全部結果，返回與重新整理後條件還在', async ({ authedPage: page, testUser }) => {
  const parent = await createE2EExpenseCategory(testUser.id, '清單餐飲');
  const child = await createE2EExpenseCategory(testUser.id, '清單午餐', parent);
  for (let day = 1; day <= 55; day += 1) await createE2ETransaction(testUser.id, { date: `2026-0${day <= 28 ? 3 : 4}-${String(day <= 28 ? day : day - 28).padStart(2, '0')}`, amount: 10, categoryId: child, note: `便當 ${day}` });
  await createE2ETransaction(testUser.id, { date: '2026-04-02', amount: 500, note: '其他花費' });
  await createE2ETransaction(testUser.id, { type: 'income', date: '2026-04-02', amount: 900, note: '其他收入' });

  await page.goto(`${LIST}?categoryId=${parent}&dateFrom=2026-03-01&dateTo=2026-04-30&type=expense`);
  const summary = page.getByLabel('全部符合條件的合計');
  await expect(summary).toContainText('−550'); // 55 筆，只載入 50 筆
  await expect(page.getByText('共 55 筆', { exact: true })).toBeVisible();
  await expect(chips(page)).toHaveCount(3);

  await page.getByRole('button', { name: '移除篩選：分類' }).click();
  await expect(summary).toContainText('−1,050');
  expect(param(page, 'categoryId')).toBeNull();
  expect(param(page, 'dateFrom')).toBe('2026-03-01');
  await page.getByRole('button', { name: '移除篩選：支出' }).click();
  await expect(summary).toContainText('+900');
  await expect(summary).toContainText('−150');
  await page.reload();
  await expect(summary).toContainText('−150');
  await expect(chips(page)).toHaveCount(1);

  await page.goBack();
  await expect(summary).toContainText('−1,050');
  await page.goBack();
  await expect(summary).toContainText('−550');
  expect(param(page, 'categoryId')).toBe(parent);
});

test('日期、帳戶、分類的標籤直接改，搜尋也找分類、標籤與金額', async ({ authedPage: page, testUser }) => {
  const category = await createE2EExpenseCategory(testUser.id, '清單交通', await createE2EExpenseCategory(testUser.id, '清單移動'));
  const today = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Taipei' }).format(new Date());
  await createE2ETransaction(testUser.id, { date: today, amount: 1234, categoryId: category, note: '客運' });
  await createE2ETransaction(testUser.id, { date: '2020-01-05', amount: 77, note: '很久以前' });
  await page.goto(ALL);
  await expect(row(page, '很久以前')).toBeVisible();
  await page.getByRole('button', { name: '日期', exact: true }).click();
  await page.getByRole('button', { name: /^本月/ }).click();
  await expect(row(page, '很久以前')).toHaveCount(0);
  await expect(page.getByRole('button', { name: /^日期：本月/ })).toBeVisible();
  await expect(page).toHaveURL(LIST); // 只看本月就是預設，網址不寫日期

  await page.getByRole('button', { name: '分類', exact: true }).click();
  await page.getByRole('searchbox', { name: '找分類' }).fill('交通');
  await page.getByRole('button', { name: '清單交通' }).click();
  await expect(page.getByRole('button', { name: '分類：清單移動 › 清單交通' })).toBeVisible();
  expect(param(page, 'dateFrom')).toBe(`${today.slice(0, 7)}-01`); // 加了別的條件，月份要寫出來
  await expect(row(page, '客運')).toBeVisible();

  await page.goto(ALL);
  const search = page.getByRole('searchbox', { name: '店名、備註、金額' });
  for (const words of ['清單交通', '1,234']) {
    await search.fill(words);
    await expect(row(page, '很久以前')).toHaveCount(0);
    await expect(row(page, '客運')).toBeVisible();
    await expect.poll(() => param(page, 'keyword')).toBe(words); // 停止打字後才寫進網址
    await search.press('Escape');
    await expect(row(page, '很久以前')).toBeVisible();
  }
});

test('注音選字中不查詢，也不觸發快速鍵', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { note: '發票測試' });
  await page.goto(ALL);
  await expect(row(page, '發票測試')).toBeVisible();
  await page.keyboard.press('/');
  const search = page.getByRole('searchbox', { name: '店名、備註、金額' });
  await expect(search).toBeFocused();
  const session = await page.context().newCDPSession(page);
  await session.send('Input.imeSetComposition', { text: 'ㄈㄚ', selectionStart: 2, selectionEnd: 2 });
  await expect(search).toHaveValue('ㄈㄚ');
  await page.waitForTimeout(500);
  expect(param(page, 'keyword')).toBeNull();
  for (const key of ['?', 'x', 'ArrowDown']) await search.evaluate((node, pressed) => node.dispatchEvent(new KeyboardEvent('keydown', { key: pressed, keyCode: 229, isComposing: true, bubbles: true, cancelable: true })), key);
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await session.send('Input.insertText', { text: '發票' });
  await expect.poll(() => param(page, 'keyword')).toBe('發票');
});

test('只用鍵盤：上下移動、打開、換下一筆、選取、關閉與說明', async ({ authedPage: page, testUser }, testInfo) => {
  for (const [index, note] of ['第三筆', '第二筆', '第一筆'].entries()) await createE2ETransaction(testUser.id, { date: `2026-02-0${index + 1}`, amount: index + 1, note });
  await page.goto(ALL);
  await expect(row(page, '第一筆')).toBeVisible();
  const title = (note: string) => row(page, note).getByRole('button', { name: note });
  await page.keyboard.press('ArrowDown');
  await expect(title('第一筆')).toBeFocused();
  await page.keyboard.press('ArrowDown');
  await expect(title('第二筆')).toBeFocused();
  await page.keyboard.press('x');
  await expect(page.getByRole('region', { name: '批次操作' })).toContainText('已選 1 筆');

  await page.keyboard.press('Enter');
  await expect(panel(page)).toContainText('第二筆');
  await expect(panel(page)).toBeFocused();
  await page.keyboard.press('ArrowDown');
  await expect(panel(page)).toContainText('第三筆');
  await page.keyboard.press('ArrowUp');
  await page.keyboard.press('ArrowUp');
  await expect(panel(page)).toContainText('第一筆');
  await assertNoSeriousA11yViolations(page, testInfo, 'transaction-panel');
  await page.keyboard.press('Escape');
  await expect(panel(page)).toHaveCount(0);
  await expect(title('第一筆')).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('region', { name: '批次操作' })).toHaveCount(0);

  await page.keyboard.press('?');
  const help = page.getByRole('dialog', { name: '快速鍵' });
  await expect(help).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(help).toBeHidden();
});

for (const { name, width } of [{ name: '電腦', width: 1440 }, { name: '手機', width: 390 }]) {
  test(`網址記住打開的是哪一筆，返回會關閉（${name}）`, async ({ authedPage: page, testUser }) => {
    const id = await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 55, note: '分享的這一筆' });
    for (let index = 0; index < 51; index += 1) await createE2ETransaction(testUser.id, { date: '2026-03-10', amount: 1, note: `其他 ${index}` });
    const detail = width > 600 ? panel(page) : page.getByRole('dialog', { name: '交易明細' });
    await page.setViewportSize({ width, height: 900 });
    await page.goto(ALL);
    await row(page, '其他 3').first().getByRole('button').first().click();
    await expect(detail).toBeVisible();
    await expect.poll(() => param(page, 'tx')).toBeTruthy();
    await page.goBack();
    await expect(detail).toBeHidden();
    expect(param(page, 'tx')).toBeNull();
    await expect(page).toHaveURL(ALL);

    // 還沒載入到的那一筆，用網址也打得開；重新整理後仍然開著，關閉後回到清單。
    await page.goto(`${ALL}&tx=${id}`);
    await expect(detail).toContainText('分享的這一筆');
    await expect.poll(() => param(page, 'tx')).toBe(id);
    await page.reload();
    await expect(detail).toContainText('−55');
    await detail.getByRole('button', { name: /^關閉/ }).click();
    await expect(detail).toBeHidden();
    await expect.poll(() => param(page, 'tx')).toBeNull();
    await expect(page.locator('[data-tx]').first()).toBeVisible();
  });
}

test('從別頁返回時，停在原本讀到的位置', async ({ authedPage: page, testUser }) => {
  for (let index = 0; index < 70; index += 1) await createE2ETransaction(testUser.id, { date: '2026-03-10', amount: 1, note: `捲動 ${index}` });
  await page.goto(`${LIST}?type=expense`);
  await page.getByRole('button', { name: '載入更多' }).click();
  await expect(page.locator('[data-tx]')).toHaveCount(70);
  await page.evaluate(() => window.scrollTo(0, 2600));
  await page.waitForTimeout(500);
  await page.getByRole('navigation', { name: '主導覽列' }).getByRole('link', { name: '帳戶' }).click();
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await page.goBack();
  await expect(page.locator('[data-tx]')).toHaveCount(70);
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBeGreaterThan(2400);
});

test('在明細就地改分類與標籤，其他內容不變', async ({ authedPage: page, testUser }) => {
  const parent = await createE2EExpenseCategory(testUser.id, '面板餐飲');
  const [from, to] = [await createE2EExpenseCategory(testUser.id, '面板早餐', parent), await createE2EExpenseCategory(testUser.id, '面板晚餐', parent)];
  await addTag(testUser.id, '出差');
  const id = await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 405, currency: 'USD', originalAmount: 12.5, categoryId: from, note: '機場' });
  const read = async () => (await page.request.get(`/api/transactions/${id}`)).json();
  const before = await read();
  await page.goto(`${ALL}&tx=${id}`);
  await panel(page).getByRole('button', { name: /^分類/ }).click();
  await page.getByRole('button', { name: '面板晚餐' }).click();
  await expect(panel(page)).toContainText('面板餐飲 › 面板晚餐');
  await expect(row(page, '機場')).toContainText('面板晚餐');
  await panel(page).getByRole('button', { name: /^標籤/ }).click();
  await page.getByRole('button', { name: '出差' }).click();
  await expect(row(page, '機場')).toContainText('出差');
  const after = await read();
  expect(after).toMatchObject({ categoryId: to, amount: before.amount, currency: 'USD', originalAmount: 12.5, fxRate: before.fxRate, note: '機場', date: '2026-02-10' });
  expect(after.tags.map((tag: { name: string }) => tag.name)).toEqual(['出差']);
});

test('打開的那一筆不在清單裡，改了之後面板也會更新', async ({ authedPage: page, testUser }) => {
  const category = await createE2EExpenseCategory(testUser.id, '清單外分類', await createE2EExpenseCategory(testUser.id, '清單外父分類'));
  const id = await createE2ETransaction(testUser.id, { date: '2020-03-10', amount: 64, note: '很久以前的' });
  await page.goto(`${LIST}?tx=${id}`);
  await expect(panel(page)).toContainText('很久以前的');
  await expect(row(page, '很久以前的')).toHaveCount(0);
  await panel(page).getByRole('button', { name: /^分類/ }).click();
  await page.getByRole('button', { name: '清單外分類' }).click();
  await expect(panel(page)).toContainText('清單外父分類 › 清單外分類');
  await panel(page).getByRole('button', { name: '編輯這筆' }).click();
  const form = page.getByRole('dialog', { name: '編輯交易' });
  await form.locator('#transaction-amount').fill('65');
  await saveButton(form).click();
  await expect(form).toBeHidden();
  await expect(panel(page)).toContainText('−65');
  // 分類還在，表示編輯表單拿到的是改過的內容。
  expect((await (await page.request.get(`/api/transactions/${id}`)).json()).categoryId).toBe(category);
});

test('一筆轉帳只列一次；只看一個帳戶時有正負號；匯出仍然有兩筆', async ({ authedPage: page, baseURL, testUser }) => {
  const { from, to } = await addTransfer(page, baseURL!, '搬錢');
  await createE2ETransaction(testUser.id, { date: '2026-02-09', amount: 20, note: '早餐' });
  await page.goto(ALL);
  await expect(page.locator('[data-tx]')).toHaveCount(2);
  await expect(page.getByText('共 2 筆', { exact: true })).toBeVisible();
  const transfer = page.locator('[data-tx]').first();
  await expect(transfer.getByRole('button', { name: '甲戶 → 乙戶' })).toBeVisible();
  await expect(transfer).toContainText('搬錢');
  await expect(transfer.locator('.tx-c-amount')).toHaveText('300');

  const download = page.waitForEvent('download');
  await page.getByRole('button', { name: '匯出' }).click();
  const csv = await readFile(await (await download).path(), 'utf8');
  // 兩筆同一天，先後順序和伺服器的匯出可能不同，內容要一樣。
  const lines = (text: string) => text.split('\r\n').sort();
  expect(lines(csv)).toEqual(lines(await (await page.request.get('/api/transactions/export')).text()));
  expect([csv.includes(',轉出,'), csv.includes(',轉入,')]).toEqual([true, true]);

  for (const [account, amount] of [[from, '−300'], [to, '+300']]) {
    await page.goto(`${LIST}?accountId=${account}`);
    await expect(page.locator('[data-tx]')).toHaveCount(1);
    await expect(page.locator('[data-tx] .tx-c-amount')).toHaveText(amount);
    await expect(row(page, '甲戶 → 乙戶')).toBeVisible();
  }
  await page.setViewportSize({ width: 390, height: 844 });
  await expect(row(page, '甲戶 → 乙戶')).toContainText('轉帳 · 搬錢');
  await expect(row(page, '甲戶 → 乙戶')).toContainText('+300');
});

test('網址指向轉入那一筆時，標示、上下一筆與關閉後的焦點都是合併的那一列', async ({ authedPage: page, baseURL, testUser }) => {
  const { out, into } = await addTransfer(page, baseURL!, '搬錢');
  await createE2ETransaction(testUser.id, { date: '2026-02-11', amount: 10, note: '後一天' });
  await createE2ETransaction(testUser.id, { date: '2026-02-09', amount: 20, note: '前一天' });
  await page.goto(`${ALL}&tx=${into}`);
  await expect(page.locator('[data-tx][data-open]')).toHaveAttribute('data-tx', out);
  await expect(panel(page)).toContainText('甲戶 → 乙戶');
  await expect(panel(page)).toContainText('搬錢');
  await panel(page).getByRole('button', { name: '下一筆' }).click();
  await expect(panel(page)).toContainText('前一天');
  await panel(page).getByRole('button', { name: '上一筆' }).click();
  await panel(page).getByRole('button', { name: '上一筆' }).click();
  await expect(panel(page)).toContainText('後一天');
  await page.goto(`${ALL}&tx=${into}`);
  await expect(page.locator('[data-tx][data-open]')).toHaveAttribute('data-tx', out);
  await page.keyboard.press('Escape');
  await expect(panel(page)).toHaveCount(0);
  await expect(page.locator(`[data-tx="${out}"] [data-open-tx]`)).toBeFocused();
});

test('刪除前說明轉帳兩邊會一起刪；刪到沒有時焦點停在空白提示', async ({ authedPage: page, baseURL }) => {
  await addTransfer(page, baseURL!, '搬錢');
  let native = 0;
  page.on('dialog', (dialog) => { native += 1; void dialog.dismiss(); });
  await page.goto(ALL);
  await expect(page.locator('[data-tx]')).toHaveCount(1);
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await expect(panel(page).getByRole('button', { name: '編輯這筆' })).toHaveCount(0);
  await panel(page).getByRole('button', { name: '刪除這筆' }).press('Enter');
  const confirm = page.getByRole('dialog', { name: '刪除這筆交易？' });
  await expect(confirm).toContainText('甲戶 → 乙戶');
  await expect(confirm).toContainText('轉帳 · 搬錢');
  await expect(confirm).toContainText('300');
  await expect(confirm).toContainText('轉出和轉入兩邊會一起刪掉');
  await expect(confirm).toContainText('刪掉後救不回來');
  await confirm.getByRole('button', { name: '刪除', exact: true }).press('Enter');
  await expect(page.locator('[data-tx]')).toHaveCount(0);
  await expect(page.getByText('已刪除「甲戶 → 乙戶」')).toBeVisible();
  await expect(page.getByRole('region', { name: '還沒有交易' })).toBeFocused();
  expect((await (await page.request.get('/api/transactions')).json()).total).toBe(0);
  expect(native).toBe(0);
});

test('手機的日期、帳戶、分類都從底部滑出，套用按鈕看得到，不會蓋在導覽列下面', async ({ authedPage: page, testUser }, testInfo) => {
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 20, note: '早餐' });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto(ALL);
  await expect(row(page, '早餐')).toBeVisible();
  for (const name of ['帳戶', '分類', '日期']) {
    await page.getByRole('main').getByRole('button', { name, exact: true }).click();
    const sheet = page.getByRole('dialog', { name: `依${name}篩選` });
    await expect(sheet).toBeVisible();
    if (name !== '日期') { await page.keyboard.press('Escape'); await expect(sheet).toBeHidden(); }
  }
  const sheet = page.getByRole('dialog', { name: '依日期篩選' });
  await expect(sheet.getByRole('button', { name: '用這段日期' })).toBeInViewport({ ratio: 1 });
  await assertNoSeriousA11yViolations(page, testInfo, 'transaction-date-sheet');
  await sheet.getByLabel('從哪一天').fill('2026-02-01');
  await sheet.getByLabel('到哪一天').fill('2026-02-28');
  await sheet.getByRole('button', { name: '用這段日期' }).click();
  await expect(sheet).toBeHidden();
  await expect.poll(() => [param(page, 'dateFrom'), param(page, 'dateTo')]).toEqual(['2026-02-01', '2026-02-28']);
  await page.goBack();
  await expect.poll(() => param(page, 'period')).toBe('all');
});

test('直的平板：更多篩選只留圖示，和其他條件同一行，仍有名稱', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 768, height: 1024 });
  await page.goto(LIST);
  const more = page.getByRole('button', { name: '更多篩選' });
  const [button, date] = [(await more.boundingBox())!, (await page.getByRole('button', { name: /^日期/ }).boundingBox())!];
  expect(button.width).toBeLessThan(60);
  expect(Math.abs(button.y - date.y)).toBeLessThan(2);
});

test('高對比模式看得出選取的列與套用中的條件', async ({ authedPage: page, testUser }) => {
  for (const note of ['選到的', '沒選的']) await createE2ETransaction(testUser.id, { date: '2026-02-10', note });
  await page.emulateMedia({ forcedColors: 'active' });
  await page.goto(`${LIST}?type=expense`);
  await row(page, '選到的').getByRole('checkbox').check();
  const bar = (note: string) => row(page, note).evaluate((element) => getComputedStyle(element, '::before').borderInlineStartWidth);
  expect([await bar('選到的'), await bar('沒選的')]).toEqual(['6px', '0px']);
  const outline = (selector: string) => page.locator(selector).first().evaluate((element) => getComputedStyle(element).outlineWidth);
  expect([await outline('.tx-chip.is-on'), await outline('.tx-chip:not(.is-on)')]).toEqual(['3px', '1px']);
});

test('離線時留著最後的內容，離線記的看得到是哪一筆', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { note: '離線前就有' });
  await page.goto(ALL);
  await expect(row(page, '離線前就有')).toBeVisible();
  await page.waitForLoadState('networkidle');
  await page.context().setOffline(true);
  await page.getByRole('banner').getByRole('button', { name: '記一筆' }).click();
  const form = page.getByRole('dialog', { name: '記一筆' });
  await form.locator('#transaction-amount').fill('987');
  await pickAnyCategory(form); // 斷線前已經讀好分類
  await saveButton(form).click();
  const queue = page.getByRole('listitem').filter({ hasText: '等連線後送出' });
  await expect(queue).toContainText('−987');
  await expect(row(page, '離線前就有')).toBeVisible();
  await page.evaluate(() => window.dispatchEvent(new CustomEvent('assetpilot:data-changed', { detail: { scope: 'transactions' } })));
  await expect(page.getByRole('alert').filter({ hasText: '目前離線，下面是最後一次讀到的內容' })).toBeVisible();
  await expect(row(page, '離線前就有')).toBeVisible();
  await page.context().setOffline(false);
  await expect(queue).toHaveCount(0);
  await expect(page.locator('[data-tx]').filter({ hasText: '−987' })).toBeVisible();
});

test('匯出的是目前篩選的全部結果', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 120, note: '=危險, "公式"' });
  await createE2ETransaction(testUser.id, { date: '2026-05-10', amount: 80, note: '不在範圍' });
  await page.goto(`${LIST}?dateFrom=2026-02-01&dateTo=2026-02-28`);
  const download = page.waitForEvent('download');
  await page.getByRole('button', { name: '匯出' }).click();
  const csv = await readFile(await (await download).path(), 'utf8');
  const official = await (await page.request.get('/api/transactions/export?dateFrom=2026-02-01&dateTo=2026-02-28')).text();
  expect(csv).toBe(official); // 欄位與寫法和伺服器的匯出相同，可以再匯入
});

test('匯出時有人改帳：重讀到完整才給檔案，一直對不起來就說沒有匯出', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { date: '2026-02-10', amount: 120, note: '便當' });
  await page.goto(`${LIST}?dateFrom=2026-02-01&dateTo=2026-02-28`);
  // 讀到的比伺服器說的少一筆，就是讀到一半有人改過。
  let reads = 0, broken = 2;
  await page.route(/\/api\/transactions\?.*limit=500/, async (route) => {
    reads += 1;
    const response = await route.fetch(), body = await response.json();
    await route.fulfill({ response, json: reads <= broken ? { ...body, total: body.total + 1 } : body });
  });
  const button = page.getByRole('button', { name: '匯出' });
  const download = page.waitForEvent('download');
  await button.click();
  expect(await readFile(await (await download).path(), 'utf8')).toContain('便當');
  expect(reads).toBe(3);

  broken = Infinity;
  let files = 0;
  page.on('download', () => { files += 1; });
  await button.click();
  await expect(page.getByText('剛才一直有人在改帳')).toBeVisible();
  expect([reads, files]).toEqual([6, 0]);
});

test('照片可以加、看大圖、刪除', async ({ authedPage: page, testUser }, testInfo) => {
  const id = await createE2ETransaction(testUser.id, { date: '2026-02-10', note: '收據' });
  await page.goto(`${ALL}&tx=${id}`);
  const photos = panel(page).getByRole('region', { name: '照片' });
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
  await photos.locator('input[type=file]').setInputFiles({ name: 'receipt.png', mimeType: 'image/png', buffer: png });
  await photos.getByRole('button', { name: '看第 1 張照片' }).click();
  const viewer = page.getByRole('dialog', { name: /receipt/ });
  await expect(viewer.getByRole('img')).toBeVisible();
  await assertNoSeriousA11yViolations(page, testInfo, 'transaction-photo');
  await viewer.getByRole('button', { name: '刪除照片' }).click();
  await expect(viewer).toContainText('救不回來');
  await viewer.getByRole('button', { name: '刪除照片' }).click();
  await expect(viewer).toHaveCount(0);
  await expect(photos.getByRole('button', { name: /看第/ })).toHaveCount(0);
  await expect(row(page, '收據').getByText('張照片')).toHaveCount(0);
});

test.describe('預設看這個月', () => {
  test.beforeEach(async ({ authedPage: page, testUser }) => {
    await page.clock.setFixedTime(new Date('2026-12-24T04:00:00Z'));
    for (const [date, amount, note] of [['2026-12-28', 2400, '跨年外套'], ['2026-12-24', 100, '今天午餐'], ['2026-12-01', 30, '月初早餐'], ['2026-11-30', 70, '上個月晚餐'], ['2025-12-24', 5, '去年今天']] as const) {
      await createE2ETransaction(testUser.id, { date, amount, note });
    }
  });
  const notes = (page: Page) => page.locator('[data-tx] [data-open-tx]');
  const dateChip = (page: Page) => page.getByRole('button', { name: /^日期/ });

  test('沒有條件時看本月，按掉日期是全部日期，重新整理、返回與加減條件都記得', async ({ authedPage: page }) => {
    await page.goto(LIST);
    await expect(notes(page)).toHaveText(['跨年外套', '今天午餐', '月初早餐']);
    await expect(dateChip(page)).toHaveText('本月 12/1–12/31');
    await expect(page).toHaveURL(LIST);
    await expect(page.getByText('含未來 2,400')).toBeVisible();

    await page.getByRole('button', { name: '移除篩選：日期' }).click();
    await expect(notes(page)).toHaveCount(5);
    expect(param(page, 'period')).toBe('all');
    await expect(page.getByText(/含未來/)).toHaveCount(0);
    await page.reload();
    await expect(notes(page)).toHaveCount(5);
    await expect(dateChip(page)).toHaveText('日期');

    // 加了條件再拿掉，仍然是全部日期。
    await page.getByRole('searchbox', { name: '店名、備註、金額' }).fill('餐');
    await expect(notes(page)).toHaveText(['今天午餐', '月初早餐', '上個月晚餐']);
    await page.getByRole('searchbox', { name: '店名、備註、金額' }).fill('');
    await expect(notes(page)).toHaveCount(5);
    expect(param(page, 'period')).toBe('all');
    await page.goBack();
    await expect(notes(page)).toHaveCount(3);
    await expect(dateChip(page)).toHaveText('本月 12/1–12/31');

    // 在本月加條件，月份要留著，也要寫在網址，分享出去才會一樣。
    await page.getByRole('searchbox', { name: '店名、備註、金額' }).fill('餐');
    await expect(notes(page)).toHaveText(['今天午餐', '月初早餐']);
    expect([param(page, 'dateFrom'), param(page, 'dateTo'), param(page, 'keyword')]).toEqual(['2026-12-01', '2026-12-31', '餐']);
  });

  test('其他頁面帶來的條件沒有日期時，不會加上月份；記一筆的網址看本月', async ({ authedPage: page }) => {
    await page.goto(`${LIST}?type=expense`);
    await expect(notes(page)).toHaveCount(5);
    await expect(dateChip(page)).toHaveText('日期');
    await page.goto(`${LIST}?action=add&date=2026-11-02`);
    const form = page.getByRole('dialog', { name: '記一筆' });
    await expect(form.locator('#transaction-date')).toHaveValue('2026-11-02');
    await form.getByRole('button', { name: '取消' }).click();
    await expect(form).toBeHidden();
    await expect(notes(page)).toHaveCount(3);
    await expect(page).toHaveURL(LIST);
  });

  test('最後面可以看上個月；沒有交易的月份說明是哪個月', async ({ authedPage: page }, testInfo) => {
    await page.goto(LIST);
    await page.getByRole('button', { name: '看 11 月' }).click();
    await expect(notes(page)).toHaveText(['上個月晚餐']);
    await expect(page.getByRole('region', { name: '交易清單' })).toBeFocused();
    expect([param(page, 'dateFrom'), param(page, 'dateTo')]).toEqual(['2026-11-01', '2026-11-30']);
    await page.getByRole('button', { name: '看 10 月' }).click();
    await expect(page.getByText('10 月還沒有交易')).toBeVisible();
    await expect(page.getByRole('main').getByRole('button', { name: '記一筆' })).toBeVisible();
    await assertNoSeriousA11yViolations(page, testInfo, 'transactions-empty-month');
    await page.getByRole('button', { name: '看 9 月' }).click();
    await expect(page.getByText('9 月還沒有交易')).toBeVisible();
    await page.goBack();
    await page.goBack();
    await expect(notes(page)).toHaveText(['上個月晚餐']);
    await page.goto(`${LIST}?dateFrom=2026-01-01&dateTo=2026-01-31`);
    await expect(page.getByRole('button', { name: '看 2025 年 12 月' })).toBeVisible();

    // 有別的條件時不說這個月沒有交易，給兩條路：不限日期，或清除條件。
    await page.goto(`${LIST}?dateFrom=2026-12-01&dateTo=2026-12-31&keyword=晚餐`);
    await expect(page.getByText('沒有符合條件的交易')).toBeVisible();
    await page.getByRole('button', { name: '看全部日期' }).click();
    await expect(notes(page)).toHaveText(['上個月晚餐']);
  });
});
