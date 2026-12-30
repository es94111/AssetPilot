// tests/e2e/quick-add.test.ts — 記一筆：任何頁面直接打開、只用鍵盤、算式、復原、接續、離線、手機鍵盤
import type { Locator } from '@playwright/test';
import { callApi } from './support/api';
import { query } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { amount, amounts, drafts, form, newAccount, openEdit, openHere, pickAnyCategory, pickType, ready, rows, saveButton, type Row } from './support/transactionForm';

const PHONE = { width: 390, height: 844 };

test('帳戶頁按快捷鍵直接打開，只用鍵盤記好，頁面留在原地而且餘額更新', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  await openHere(page);
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await expect(amount(page)).toBeFocused();
  // 打開之後 5 個按鍵：4 3 1、Alt+1 選分類、Enter 存好。
  for (const key of ['4', '3', '1', 'Alt+1', 'Enter']) await page.keyboard.press(key);
  await expect(form(page)).toBeHidden();
  await expect(page.getByRole('status').filter({ hasText: /已記 .+ 431・今天共 431/ })).toBeVisible();
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await expect(page.locator('#main-content').getByText(/−.*431/).first()).toBeVisible();
  // 頁面更新後，鍵盤的位置仍在內容裡，不會回到頁首。
  await expect.poll(() => page.evaluate(() => !!document.activeElement?.closest('#main-content'))).toBe(true);
  expect(await amounts(page)).toEqual([431]);
});

test('網址帶 action=add 時在那一頁打開，參數會拿掉，重新整理不會又打開', async ({ authedPage: page }) => {
  await page.goto('/finance/reports?action=add&date=2026-01-04');
  await expect(form(page)).toBeVisible();
  await expect(page.locator('#transaction-date')).toHaveValue('2026-01-04');
  await expect(page).toHaveURL(url => url.pathname === '/finance/reports' && !url.searchParams.has('action') && !url.searchParams.has('date'));
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeHidden();
  await page.reload();
  await ready(page);
  await expect(form(page)).toHaveCount(0);
});

test('搜尋面板的記一筆也在原地打開', async ({ authedPage: page }) => {
  await page.goto('/finance/budget');
  await ready(page);
  await page.keyboard.press('Control+k');
  await page.getByRole('dialog', { name: '搜尋' }).getByRole('combobox').fill('記一筆');
  await page.keyboard.press('Enter');
  await expect(form(page)).toBeVisible();
  await expect(page).toHaveURL(/\/finance\/budget$/);
});

test('可以打算式，送出的是算好的金額；在分類上按數字選建議', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await openHere(page);
  await page.keyboard.type('1200+85*2');
  await expect(amount(page)).toHaveValue('1,200 + 85 × 2');
  await expect(form(page).locator('output')).toHaveText('= 1,370');
  await page.keyboard.press('Tab');
  await page.keyboard.type('7-11 咖啡');
  await expect(page.locator('#transaction-note')).toHaveValue('7-11 咖啡');
  await expect(page.locator('#transaction-category')).toHaveAttribute('data-value', '');
  await page.keyboard.press('Tab');
  await page.keyboard.press('2');
  await expect(page.locator('#transaction-category')).not.toHaveAttribute('data-value', '');
  await page.keyboard.press('Enter');
  await expect(form(page)).toBeHidden();
  expect((await rows(page)).map((row) => [Number(row.amount), row.note])).toEqual([[1370, '7-11 咖啡']]);
});

test('沒有金額、除以零或沒選分類都不送出，並說明原因', async ({ authedPage: page }) => {
  const sent: string[] = [];
  page.on('request', (request) => { if (request.method() === 'POST' && new URL(request.url()).pathname === '/api/transactions') sent.push(request.url()); });
  await page.goto('/dashboard');
  await openHere(page);
  await page.keyboard.press('Enter');
  await expect(form(page).getByRole('alert')).toHaveText('先輸入金額');
  await expect(amount(page)).toBeFocused();
  await page.keyboard.type('5/0');
  await page.keyboard.press('Enter');
  await expect(form(page).getByRole('alert')).toHaveText('不能除以 0');
  await amount(page).fill('50');
  await page.keyboard.press('Enter');
  await expect(form(page).getByRole('alert')).toHaveText('選一個分類');
  await expect(page.locator('#transaction-category')).toBeFocused();
  expect(sent).toEqual([]);
});

test('注音選字時按 Enter 只是選字，不會送出', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await openHere(page);
  await page.keyboard.type('60');
  await pickAnyCategory(form(page));
  await page.locator('#transaction-note').focus();
  const session = await page.context().newCDPSession(page);
  await session.send('Input.imeSetComposition', { text: 'ㄎㄚ', selectionStart: 2, selectionEnd: 2 });
  await page.keyboard.press('Enter');
  await page.waitForTimeout(300);
  await expect(form(page)).toBeVisible();
  expect(await amounts(page)).toEqual([]);
  await session.send('Input.insertText', { text: '咖啡' });
  await expect(page.locator('#transaction-note')).toHaveValue('咖啡');
  await page.keyboard.press('Enter');
  await expect(form(page)).toBeHidden();
  expect(await amounts(page)).toEqual([60]);
});

test('Ctrl+Enter 存好再記一筆，留下日期與帳戶，兩筆的識別碼不同', async ({ authedPage: page }) => {
  const bank = await newAccount(page, '薪轉戶');
  const refs: string[] = [];
  page.on('request', (request) => { if (request.method() === 'POST' && new URL(request.url()).pathname === '/api/transactions') refs.push(request.postDataJSON().clientRef); });
  await page.goto('/dashboard');
  await openHere(page);
  await page.keyboard.type('70');
  await page.locator('#transaction-account').selectOption(bank);
  await page.locator('#transaction-date').fill('2026-02-03');
  await page.locator('#transaction-note').fill('第一筆');
  await pickAnyCategory(form(page));
  await page.keyboard.press('Control+Enter');
  await expect(form(page).getByRole('status').filter({ hasText: '已記' })).toBeVisible();
  await expect(amount(page)).toBeFocused();
  await expect(amount(page)).toHaveValue('');
  await expect(page.locator('#transaction-note')).toHaveValue('');
  await expect(page.locator('#transaction-date')).toHaveValue('2026-02-03');
  await expect(page.locator('#transaction-account')).toHaveValue(bank);
  for (const key of ['8', '0', 'Alt+1', 'Enter']) await page.keyboard.press(key);
  await expect(form(page)).toBeHidden();
  expect((await rows(page)).map((row) => `${row.date} ${row.accountId} ${Number(row.amount)}`).sort()).toEqual([`2026-02-03 ${bank} 70`, `2026-02-03 ${bank} 80`]);
  expect(new Set(refs).size).toBe(2);
});

test('沒存就關掉可以接續，登出後清掉', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await openHere(page);
  await page.keyboard.type('128');
  await page.locator('#transaction-note').fill('全聯');
  await pickAnyCategory(form(page));
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeHidden();

  await page.reload();
  await openHere(page);
  await expect(amount(page)).toHaveValue('');
  await expect(form(page).getByText(/上次還沒存：.+ 128/)).toBeVisible();
  await form(page).getByRole('button', { name: '接續' }).click();
  await expect(amount(page)).toHaveValue('128');
  await expect(page.locator('#transaction-note')).toHaveValue('全聯');
  await expect(page.locator('#transaction-category')).not.toHaveAttribute('data-value', '');
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeHidden();
  expect(await drafts(page)).toBe(1);

  await page.goto('/settings/account');
  await page.getByRole('region', { name: '登出與刪除' }).getByRole('button', { name: '登出', exact: true }).click();
  await expect(page).toHaveURL(/\/login$/);
  expect(await drafts(page)).toBe(0);
});

test('沒收到回應就關掉，下次接續再存仍然只有一筆', async ({ authedPage: page }) => {
  await page.route('**/api/transactions', async (route) => {
    if (route.request().method() !== 'POST') return route.fallback();
    await route.fetch(); // 伺服器有收到
    await route.fulfill({ status: 504, json: { error: 'gateway timeout' } });
  }, { times: 1 });
  await page.goto('/dashboard');
  await openHere(page);
  await page.keyboard.type('120');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(form(page).getByText('gateway timeout')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(form(page)).toBeHidden();
  await page.reload();
  await openHere(page);
  await form(page).getByRole('button', { name: '接續' }).click();
  await amount(page).fill('150');
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  expect(await amounts(page)).toEqual([150]);
  expect(await drafts(page)).toBe(0);
});

test('復原會刪掉剛記的那一筆，刪不掉時不說已復原', async ({ authedPage: page }) => {
  await page.goto('/finance/transactions?period=all');
  await openHere(page);
  for (const key of ['9', '9', 'Alt+1', 'Enter']) await page.keyboard.press(key);
  const undo = page.getByRole('button', { name: '復原', exact: true });
  await expect(undo).toBeVisible();
  await page.route('**/api/transactions/*', (route) => (route.request().method() === 'DELETE' ? route.fulfill({ status: 500, json: { error: 'x' } }) : route.fallback()));
  await undo.click();
  await expect(page.getByText('沒有復原成功')).toBeVisible();
  await expect(page.getByText(/^已復原/)).toHaveCount(0);
  expect(await amounts(page)).toEqual([99]);
  await page.unroute('**/api/transactions/*');

  await openHere(page);
  for (const key of ['7', '7', 'Alt+1', 'Enter']) await page.keyboard.press(key);
  await expect(page.locator('[data-tx]')).toHaveCount(2);
  await undo.last().click();
  await expect(page.getByText(/已復原 .+ 77/)).toBeVisible();
  await expect(page.locator('[data-tx]')).toHaveCount(1);
  expect(await amounts(page)).toEqual([99]);
});

test('離線時記好的那一筆可以收回，連線後不會送出', async ({ authedPage: page, context, testUser }) => {
  await page.goto('/dashboard');
  await openHere(page);
  await context.setOffline(true);
  for (const key of ['5', '5', 'Alt+1', 'Enter']) await page.keyboard.press(key);
  await expect(page.getByText('已離線儲存')).toBeVisible();
  const queued = () => page.evaluate((id) => localStorage.getItem(`assetpilot.offlineQueue.${id}`) ?? '', testUser.id);
  await expect.poll(queued).toContain('payload');
  await page.getByRole('button', { name: '復原', exact: true }).click();
  await expect(page.getByText(/已復原 .+ 55/)).toBeVisible();
  expect(await queued()).not.toContain('payload');
  await context.setOffline(false);
  await page.waitForTimeout(800);
  expect(await amounts(page)).toEqual([]);
});

test('外幣刷卡帶入匯率與手續費，可以自己改', async ({ authedPage: page }) => {
  const card = await newAccount(page, '海外卡', { category: 'credit_card', overseasFeeRate: 1.5 });
  await page.route('**/api/exchange-rates/refresh', (route) => route.fulfill({ json: { rates: [{ currency: 'USD', rateToTwd: 32 }] } }));
  await page.goto('/dashboard');
  await openHere(page);
  await page.locator('#transaction-account').selectOption(card);
  await page.locator('#transaction-currency').selectOption('USD');
  await amount(page).fill('12.5');
  await pickAnyCategory(form(page));
  const line = form(page).locator('.txf-rate');
  await expect(line).toHaveText(/NT\$\s?400・匯率 32・手續費 6/);
  await line.click();
  await page.locator('#transaction-fx-rate').fill('30');
  await expect(line).toContainText('375');
  await page.locator('#transaction-fx-fee').fill('10');
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  const saved = await rows(page);
  const [row] = saved.filter((item) => !item.isFxFee);
  const fee = (list: Row[]) => list.filter((item) => item.isFxFee).map((item) => Number(item.amount));
  expect([row.currency, Number(row.originalAmount), Number(row.amount), Number(row.fxRate)]).toEqual(['USD', 12.5, 375, 30]);
  expect(fee(saved)).toEqual([10]);

  // 只改備註時，自己填過的手續費與匯率不能變回自動算的。
  await page.goto('/finance/transactions?period=all');
  const dialog = await openEdit(page, page.getByRole('row').filter({ hasText: 'US$' }).first());
  await expect(dialog.locator('.txf-rate')).toContainText('手續費 10');
  await page.locator('#transaction-note').fill('只改備註');
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  const edited = await rows(page);
  expect(edited.find((item) => !item.isFxFee)).toMatchObject({ note: '只改備註', amount: 375, originalAmount: 12.5 });
  expect(fee(edited)).toEqual([10]);

  // 清空手續費，就照費率重新計算：375 × 1.5% ＝ 6。
  await openEdit(page, page.getByRole('row').filter({ hasText: 'US$' }).first());
  await dialog.locator('.txf-rate').click();
  await page.locator('#transaction-fx-fee').fill('');
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  expect(fee(await rows(page))).toEqual([6]);
});

test('讀不到原本的手續費時不存，免得改掉它', async ({ authedPage: page }) => {
  const card = await newAccount(page, '海外卡', { category: 'credit_card', overseasFeeRate: 1.5 });
  const category = (await callApi<{ id: string; type: string; parentId?: string }[]>(page, 'GET', '/api/categories')).find((item) => item.type === 'expense' && item.parentId)!;
  const { feeId } = await callApi<{ feeId: string }>(page, 'POST', '/api/transactions', {
    type: 'expense', date: '2026-01-05', amount: 100, originalAmount: 100, currency: 'USD', fxRate: 30, fxFee: 7, accountId: card, categoryId: category.id, note: '訂閱', tagIds: [],
  });
  expect(feeId).toBeTruthy();
  await page.route(`**/api/transactions/${feeId}`, (route) => route.fulfill({ status: 503, json: { error: 'x' } }), { times: 1 });
  await page.goto('/finance/transactions?period=all');
  const dialog = await openEdit(page, page.getByRole('row').filter({ hasText: '訂閱' }));
  await page.locator('#transaction-note').fill('訂閱月費');
  await saveButton(dialog).click();
  await expect(dialog.getByText('讀不到這一筆原本的手續費')).toBeVisible();
  await expect(dialog.locator('.txf-rate')).toContainText('手續費 7');
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  expect((await rows(page)).filter((item) => item.isFxFee).map((item) => Number(item.amount))).toEqual([7]);
});

test('停用的信用卡不能選來記支出', async ({ authedPage: page }) => {
  const card = await newAccount(page, '舊卡', { category: 'credit_card' });
  await query('UPDATE accounts SET is_active = 0 WHERE id = $1', [card]);
  await page.goto('/dashboard');
  await openHere(page);
  const option = page.locator(`#transaction-account option[value="${card}"]`);
  await expect(option).toHaveText('舊卡（已停用）');
  await expect(option).toBeDisabled();
});

test('轉帳可以對調，並寫出轉出後的餘額', async ({ authedPage: page }) => {
  const [a, b] = [await newAccount(page, '甲', { initialBalance: 1000 }), await newAccount(page, '乙', { initialBalance: 300 })];
  await page.goto('/dashboard');
  await openHere(page);
  await pickType(form(page), '轉帳');
  await page.locator('#transaction-from').selectOption(b);
  await page.locator('#transaction-to').selectOption(a);
  await amount(page).fill('200');
  await expect(form(page).getByText('轉出後 乙 剩下').locator('..')).toContainText('100');
  await form(page).getByRole('button', { name: '轉出和轉入對調' }).click();
  await expect(form(page).getByText('轉出後 甲 剩下').locator('..')).toContainText('800');
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  expect((await rows(page)).map((row) => `${row.type} ${row.accountId}`).sort()).toEqual([`transfer_in ${b}`, `transfer_out ${a}`]);
});

test('轉入帳戶不會自動帶，沒選就不送出；只用鍵盤也能選好存好', async ({ authedPage: page }) => {
  const [a, b] = [await newAccount(page, '甲', { initialBalance: 1000 }), await newAccount(page, 'B 乙')];
  const sent: string[] = [];
  page.on('request', (request) => { if (request.method() === 'POST' && request.url().includes('/api/transactions')) sent.push(request.url()); });
  await page.goto('/dashboard');
  await openHere(page);
  await pickType(form(page), '轉帳');
  const [from, to] = [page.locator('#transaction-from'), page.locator('#transaction-to')];
  await expect(from).not.toHaveValue('');
  await expect(to).toHaveValue('');
  await expect(to.locator('option:checked')).toHaveText('選擇帳戶');
  await amount(page).fill('200');
  await page.keyboard.press('Enter');
  await expect(form(page).getByRole('alert')).toHaveText('還沒選轉入帳戶');
  await expect(to).toBeFocused();
  expect(sent).toEqual([]);

  // 金額之後按 Tab 就是轉出、轉入，選好按 Enter 存好。
  await amount(page).focus();
  await page.keyboard.press('Tab');
  await expect(from).toBeFocused();
  await from.selectOption(a);
  await page.keyboard.press('Tab');
  await expect(to).toBeFocused();
  // macOS 的方向鍵會打開系統選單，改用首字母選擇，兩條路徑都只用鍵盤。
  if (process.platform === 'darwin') {
    await page.keyboard.press('b');
  } else {
    for (let step = 0; step < 10 && await to.inputValue() !== b; step += 1) await page.keyboard.press('ArrowDown');
  }
  await expect(to).toHaveValue(b);
  await expect(form(page).getByRole('alert')).toHaveCount(0);
  await page.keyboard.press('Enter');
  await expect(form(page)).toBeHidden();
  expect((await rows(page)).map((row) => `${row.type} ${row.accountId}`).sort()).toEqual([`transfer_in ${b}`, `transfer_out ${a}`]);
});

test('高對比模式看得出選了哪個分類與建議', async ({ authedPage: page }) => {
  await page.emulateMedia({ forcedColors: 'active' });
  await page.goto('/dashboard');
  await openHere(page);
  const looks = (target: Locator) => target.evaluate((element) => getComputedStyle(element).backgroundColor);
  const quick = page.locator('.txf-quick');
  await quick.nth(0).click();
  await expect.poll(async () => await looks(quick.nth(0)) !== await looks(quick.nth(1))).toBe(true);
  await page.setViewportSize(PHONE);
  const chosen = page.locator('.txf-tile[aria-pressed="true"]');
  await expect(chosen).toHaveCount(1);
  await expect.poll(async () => await looks(chosen) !== await looks(page.locator('.txf-tile[aria-pressed="false"]').first())).toBe(true);
});

test('編輯改過才問要不要放棄，沒改過直接關閉', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 260, note: '合成早餐' });
  await page.goto('/finance/transactions?period=all');
  const edit = page.getByRole('button', { name: '編輯這筆' });
  const dialog = await openEdit(page, page.getByRole('row').filter({ hasText: '合成早餐' }));
  await expect(amount(page)).toHaveValue('260');
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await expect(edit).toBeFocused();

  await edit.click();
  await amount(page).fill('280');
  await page.keyboard.press('Escape');
  const ask = page.getByRole('dialog', { name: '放棄這次的修改？' });
  await ask.getByRole('button', { name: '繼續編輯' }).click();
  await expect(amount(page)).toHaveValue('280');
  await saveButton(dialog).click();
  await expect(dialog).toBeHidden();
  expect(await amounts(page)).toEqual([280]);
});

test('從明細再記一筆，帶入內容、日期是今天，原本那一筆不變', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 95, note: '合成珍奶', date: '2026-01-05' });
  await page.goto('/finance/transactions?period=all');
  await page.getByRole('row').filter({ hasText: '合成珍奶' }).click();
  await page.getByRole('button', { name: '再記一筆', exact: true }).click();
  await expect(amount(page)).toHaveValue('95');
  await expect(page.locator('#transaction-note')).toHaveValue('合成珍奶');
  await expect(page.locator('#transaction-date')).not.toHaveValue('2026-01-05');
  await pickAnyCategory(form(page));
  await amount(page).fill('100');
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  expect(await amounts(page)).toEqual([95, 100]);
  expect((await rows(page)).filter((row) => row.date === '2026-01-05').map((row) => Number(row.amount))).toEqual([95]);
});

test('先開好頁面才斷線，仍然選得到帳戶與分類', async ({ authedPage: page, context }) => {
  await page.goto('/finance/budget');
  await ready(page);
  await page.waitForLoadState('networkidle');
  await context.setOffline(true);
  await openHere(page);
  await expect(page.locator('#transaction-account')).toHaveValue(/.+/);
  await amount(page).fill('77');
  await pickAnyCategory(form(page));
  await saveButton(form(page)).click();
  await expect(form(page)).toBeHidden();
  await context.setOffline(false);
  await expect.poll(() => amounts(page)).toEqual([77]);
  expect((await rows(page))[0].accountId).toBeTruthy();
});

test('辨識結果不蓋掉改過的金額，存好之後才回來的結果不影響下一筆', async ({ authedPage: page }) => {
  const holds: (() => void)[] = [];
  await page.route('**/api/transactions/receipt-ocr', async (route) => {
    await new Promise<void>((resolve) => { holds.push(resolve); });
    await route.fulfill({ json: { status: 'ok', draft: { amount: 999, currency: 'TWD', date: '2026-03-04', merchant: '收據上的店' } } }).catch(() => {});
  });
  await page.route('**/api/transactions/*/attachments', (route) => (route.request().method() === 'POST' ? route.fulfill({ status: 500, json: { error: '空間不足' } }) : route.fallback()));
  const picture = { name: 'receipt.png', mimeType: 'image/png', buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64') };
  const scan = () => form(page).locator('.txf-extras input[type="file"]').setInputFiles(picture);
  await page.goto('/dashboard');
  await openHere(page);
  await scan();
  await expect.poll(() => holds.length).toBe(1);
  await amount(page).fill('45');
  holds[0]();
  await expect(page.locator('#transaction-note')).toHaveValue('收據上的店');
  await expect(page.locator('#transaction-date')).toHaveValue('2026-03-04');
  await expect(amount(page)).toHaveValue('45');

  await form(page).getByRole('button', { name: '照片 1' }).click();
  await form(page).getByRole('listitem').getByRole('button', { name: '掃收據' }).click();
  await expect.poll(() => holds.length).toBe(2);
  await pickAnyCategory(form(page));
  await page.keyboard.press('Control+Enter');
  // 交易記好了，照片沒傳上去要講清楚，不能讓人以為整筆失敗又記一次。
  await expect(page.getByText('交易已建立，但空間不足')).toBeVisible();
  await expect(amount(page)).toHaveValue('');
  holds[1]();
  await page.waitForTimeout(500);
  await expect(amount(page)).toHaveValue('');
  await expect(page.locator('#transaction-note')).toHaveValue('');
  expect(await amounts(page)).toEqual([45]);
});

test('檢視者在任何頁面都打不開，網址參數也一樣', async ({ authedPage: page, testUser }) => {
  await page.route('**/api/ledgers', (route) => route.fulfill({ json: [{ id: `personal:${testUser.id}`, name: '唯讀帳本', isPersonal: true, isShared: false, role: 'viewer', timezone: 'Asia/Taipei' }] }));
  await page.goto('/finance/budget?action=add');
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveAccessibleDescription('唯讀');
  await page.keyboard.press('Alt+n');
  await expect(form(page)).toHaveCount(0);
});
