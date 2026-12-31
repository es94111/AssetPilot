// tests/e2e/ledger-invites.test.ts — 帳本邀請：不點信也看得到、從連結打開的每一種狀態、登入頁、加入之後，以及邀請的人這一側
import type { Page, TestInfo } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query } from './support/db';
import { test as base, expect } from './support/fixtures';
import { addMember, callAs, confirmEmail, DAY, HOUR, invite, openLedger, removeLedger, roles, settle } from './support/invites';
import { forget, played, recordMotion, settled } from './support/motion';
import { createE2ELogin, createE2ETestUser, createE2ETransaction, deleteE2ETestUser, type E2ETestUser } from './support/testUser';
import { forceTheme } from './support/theme';
import { amount, form, openHere, pickAnyCategory, saveButton } from './support/transactionForm';

const PHONE = { width: 390, height: 844 };
const PAGE = '/settings/ledgers';

/** 小華有一本「我們家」。登入的人已經證明過信箱。 */
const test = base.extend<{ hua: E2ETestUser; family: { id: string; name: string } }>({
  hua: async ({}, use) => {
    const user = await createE2ETestUser({ displayName: '小華' });
    await use(user);
    await deleteE2ETestUser(user.id);
  },
  family: async ({ hua, testUser }, use) => {
    await confirmEmail(testUser);
    const ledger = await openLedger(hua, '我們家');
    await use(ledger);
    await removeLedger(ledger.id);
  },
});

const card = (page: Page, state?: string) => page.locator(state ? `[data-invite="${state}"]` : '[data-invite]');
const press = (page: Page, name: string | RegExp) => card(page).first().getByRole('button', { name, exact: typeof name === 'string' }).click();
const bell = (page: Page) => page.getByRole('banner').getByRole('button', { name: /^待處理/ });
const active = (page: Page) => page.getByRole('combobox', { name: '目前帳本', exact: true });
const todo = (page: Page) => page.getByRole('main').getByRole('region', { name: '待處理' });
const dialog = (page: Page) => page.getByRole('dialog');
const ready = (page: Page) => expect(page.locator('[data-home="ready"]')).toBeVisible();
const home = async (page: Page) => { await page.goto('/dashboard'); await ready(page); };
const url = (page: Page) => { const { pathname, search } = new URL(page.url()); return pathname + search; };
/** 恢復連線時會重新讀取，不必等一分鐘。 */
const reread = async (page: Page) => {
  const read = page.waitForResponse((reply) => new URL(reply.url()).pathname === '/api/ledgers/invitations');
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await read;
};
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);

test.describe('不點信也會提醒', () => {
  test('登入就看得到是誰、哪一本、能做什麼；加入後停在那本帳的首頁，說明只出現一次', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const offer = page.getByRole('region', { name: '小華 邀請你一起記「我們家」' });
    for (const text of [hua.email, '加入後，你可以記帳和修改。', '帳本裡的人會看到你的名字和信箱。你的個人帳本還是只有你看得到。']) await expect(offer).toContainText(text);
    await expect(offer).toContainText(/\d+ 月 \d+ 日 \d\d:\d\d 到期/);
    await expect(bell(page)).toHaveAccessibleName('待處理，1 件');

    await press(page, '加入帳本');
    await expect(card(page, 'welcome')).toContainText('你加入「我們家」了');
    await expect(card(page, 'welcome')).toContainText('現在記的帳會放進這本，大家都看得到');
    await expect(card(page, 'welcome').getByRole('heading')).toBeFocused();
    expect(url(page)).toBe('/dashboard');
    await expect(active(page)).toHaveValue(family.id);
    await expect(bell(page)).toHaveAccessibleName('待處理');
    expect(await roles(family.id)).toEqual({ [hua.id]: 'owner', [testUser.id]: 'editor' });
    // 帳本還是空的，下面照舊是第一筆的說明。
    await expect(page.getByRole('main').getByText('還沒有人記帳')).toBeVisible();

    // 重新整理還在；離開首頁再回來就不再說明。
    await page.reload();
    await expect(card(page, 'welcome')).toBeVisible();
    await card(page, 'welcome').getByRole('link', { name: '看有誰' }).click();
    await expect(page.locator(`[data-ledger-detail="${family.id}"]`)).toBeVisible();
    await expect(page.getByRole('region', { name: '成員', exact: true })).toContainText('小華');
    await page.goBack();
    await ready(page);
    await expect(card(page)).toHaveCount(0);
  });

  test('加入後從說明卡記一筆，記到那一本；也可以馬上換回個人帳本', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await press(page, '加入帳本');
    await card(page, 'welcome').getByRole('button', { name: '記一筆' }).click();
    await expect(form(page).getByTestId('to-ledger')).toHaveText('記到我們家');
    await expect(card(page, 'welcome')).toHaveCount(0);
    await page.keyboard.press('Escape');
    await expect(form(page)).toHaveCount(0);

    await page.evaluate((ledgerId) => sessionStorage.setItem('assetpilot:joined-ledger', JSON.stringify({ ledgerId, ledgerName: '我們家', role: 'editor' })), family.id);
    await page.reload();
    await press(page, '換到個人帳本');
    await expect(active(page)).toHaveValue(/^personal:/);
    await ready(page);
    await expect(card(page)).toHaveCount(0);
  });

  test('只能看的人：先說不能改，加入後沒有記一筆，也不說記的帳會放進來', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email, role: 'viewer' });
    await home(page);
    await expect(card(page, 'offer')).toContainText('加入後，你只能看，不能新增或修改。');
    await press(page, '加入帳本');
    const welcome = card(page, 'welcome');
    await expect(welcome).toContainText('你看得到這本帳全部的內容，不能新增或修改');
    await expect(welcome.getByRole('button')).toHaveText(['', '換到個人帳本']); // 第一顆是只有圖示的關閉
    await expect(page.getByRole('main').getByText('這本帳還沒有紀錄')).toBeVisible();
    await welcome.getByRole('button', { name: '關閉' }).click();
    await expect(welcome).toHaveCount(0);
    await page.reload();
    await ready(page);
    await expect(card(page)).toHaveCount(0);
  });

  test('晚點再說：收成待處理的一列，重新整理仍收著，鈴鐺數字不變；從那裡可以再打開', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await press(page, '晚點再說');
    await expect(card(page)).toHaveCount(0);
    await expect(page.getByRole('status').filter({ hasText: '邀請還留著，在「待處理」裡找得到' })).toBeVisible();
    await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
    await expect(todo(page)).toBeFocused(); // 原本的按鈕不見了
    await page.reload();
    await ready(page);
    await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
    await expect(card(page)).toHaveCount(0);
    await expect(bell(page)).toHaveAccessibleName('待處理，1 件');

    await todo(page).getByRole('link', { name: /^看邀請/ }).click();
    await expect(page).toHaveURL(/\/settings\/ledgers\?invited=1$/);
    await expect(card(page, 'offer').getByRole('heading')).toBeFocused();
    await press(page, '晚點再說');
    await expect(card(page)).toHaveCount(0);
    expect(url(page)).toBe(PAGE);
    // 還留著，鈴鐺點進來馬上又看得到。
    await bell(page).click();
    await dialog(page).getByRole('link', { name: /小華 邀請你一起記「我們家」/ }).click();
    await expect(card(page, 'offer').getByRole('heading')).toBeFocused();
  });

  test('收起來的邀請，剩不到一天時再展開一次', async ({ authedPage: page, testUser, hua, family }) => {
    const { id } = await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await press(page, '晚點再說');
    await expect(todo(page)).toBeVisible();
    await query('UPDATE ledger_invitations SET expires_at = $2 WHERE id = $1', [id, Date.now() + 5 * HOUR]);
    await home(page);
    await expect(card(page, 'offer')).toContainText(/快到期了，(今天|明天) \d\d:\d\d 之後就不能用。/);
    await press(page, '晚點再說');
    await expect(card(page)).toHaveCount(0);
    await home(page);
    await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
    await expect(card(page)).toHaveCount(0);
  });

  test('正在看的時候進入最後一天，說法自己換；到期的那一刻自己消失', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email, expiresIn: DAY + 4000 });
    await home(page);
    await expect(card(page, 'offer')).toContainText('到期');
    await expect(card(page, 'offer')).toContainText('快到期了', { timeout: 15_000 });
    await query('UPDATE ledger_invitations SET expires_at = $2 WHERE ledger_id = $1', [family.id, Date.now() + 3000]);
    await reread(page);
    await expect(card(page)).toHaveCount(0, { timeout: 15_000 });
    await expect(bell(page)).toHaveAccessibleName('待處理');
  });

  test('有兩個以上只展開最新的一張，其他寫還有幾個；收起來時一起收', async ({ authedPage: page, testUser, hua, family }) => {
    const club = await openLedger(hua, '登山社');
    try {
      await invite({ ledger: family, from: hua, to: testUser.email, sentAgo: DAY });
      await invite({ ledger: club, from: hua, to: testUser.email, role: 'viewer' });
      await home(page);
      await expect(card(page)).toHaveCount(1);
      await expect(card(page)).toContainText('小華 邀請你一起記「登山社」');
      await expect(bell(page)).toHaveAccessibleName('待處理，2 件');
      await bell(page).click();
      await expect(dialog(page).getByRole('listitem')).toHaveText(['2 個帳本邀請還沒回覆登山社、我們家']);
      await page.keyboard.press('Escape');

      await press(page, '晚點再說');
      await expect(todo(page)).toContainText('2 個帳本邀請還沒回覆');
      await expect(card(page)).toHaveCount(0);

      await page.evaluate(() => localStorage.clear());
      await home(page);
      await card(page).getByRole('link', { name: '還有 1 個邀請' }).click();
      await expect(card(page)).toHaveCount(2);
      // 回覆其中一個，另一個還在，焦點接到它。
      await card(page).filter({ hasText: '登山社' }).getByRole('button', { name: '拒絕「登山社」的邀請' }).click();
      await dialog(page).getByRole('button', { name: '拒絕邀請' }).click();
      await expect(card(page)).toHaveCount(1);
      await expect(card(page).getByRole('heading', { name: '小華 邀請你一起記「我們家」' })).toBeFocused();
    } finally {
      await removeLedger(club.id);
    }
  });

  test('拒絕前先說會怎樣，焦點在先不要；拒絕後邀請的人看得到，連結也失效', async ({ browser, baseURL, authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await press(page, '拒絕「我們家」的邀請');
    await expect(dialog(page)).toContainText('拒絕這個邀請？');
    for (const text of ['邀請會從你這裡消失，也不會再提醒', '對方會看到你選擇不加入', '改變主意的話，請對方再邀請一次']) await expect(dialog(page)).toContainText(text);
    await expect(dialog(page).getByRole('button', { name: '先不要' })).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(dialog(page)).toHaveCount(0);
    await expect(card(page, 'offer')).toBeVisible();

    await press(page, '拒絕「我們家」的邀請');
    await dialog(page).getByRole('button', { name: '拒絕邀請' }).click();
    await expect(page.getByRole('status').filter({ hasText: '已拒絕「我們家」的邀請' })).toBeVisible();
    await expect(card(page)).toHaveCount(0);
    await expect(bell(page)).toHaveAccessibleName('待處理');
    await home(page);
    await expect(card(page)).toHaveCount(0);

    await page.goto(`${PAGE}?invite=${token}`);
    await expect(card(page, 'refused')).toContainText('你拒絕過這個邀請');
    await expect(card(page, 'refused')).toContainText('想加入「我們家」的話，請 小華 再邀請一次。');
    expect(await roles(family.id)).toEqual({ [hua.id]: 'owner' });

    const context = await browser.newContext({ baseURL, extraHTTPHeaders: { 'X-Forwarded-For': '198.19.7.7' }, serviceWorkers: 'block' });
    try {
      await context.addCookies([{ name: 'authToken', value: hua.token, url: baseURL }]);
      const theirs = await context.newPage();
      await theirs.goto(`${PAGE}?ledger=${family.id}`);
      const pending = theirs.getByRole('region', { name: '等對方加入' });
      await expect(pending).toContainText('可編輯・對方選擇不加入');
      await expect(theirs.getByRole('region', { name: '操作紀錄' })).toContainText('選擇不加入帳本');
      // 看不到的事不能透露：有沒有帳號、看過了沒有。
      await expect(pending).not.toContainText(/已讀|看過|註冊|帳號/);
    } finally {
      await context.close();
    }
  });

  test('拒絕時沒收到回應：視窗留著，不說已經拒絕，再按一次就好', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await page.route('**/api/ledgers/invitations/decline', async (route) => { await route.fetch(); await route.abort(); });
    await press(page, '拒絕「我們家」的邀請');
    await dialog(page).getByRole('button', { name: '拒絕邀請' }).click();
    await expect(dialog(page).getByRole('alert')).toContainText('不確定有沒有拒絕');
    await page.unroute('**/api/ledgers/invitations/decline');
    await dialog(page).getByRole('button', { name: '拒絕邀請' }).click();
    await expect(dialog(page)).toHaveCount(0);
    await expect(card(page)).toHaveCount(0);
  });

  test('人不在首頁時什麼都不跳，只有鈴鐺多一件', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await page.goto('/finance/accounts');
    await expect(bell(page)).toHaveAccessibleName('待處理，1 件');
    await expect(card(page)).toHaveCount(0);
    await expect(page.locator('[data-ui-toasts]').getByRole('status')).toHaveCount(0);
    await bell(page).click();
    const row = dialog(page).getByRole('listitem').first();
    await expect(row).toContainText('小華 邀請你一起記「我們家」');
    await expect(row).toContainText(/還沒回覆，\d+ 月 \d+ 日 \d\d:\d\d 到期/);
    await row.getByRole('link').click();
    await expect(page).toHaveURL(/\/settings\/ledgers\?invited=1$/);
    await expect(card(page, 'offer').getByRole('heading')).toBeFocused();
  });

  test('正在記一筆時邀請進來：焦點和打到一半的內容都不變，關掉以後才看到', async ({ authedPage: page, testUser, hua, family }) => {
    await home(page);
    await openHere(page);
    await amount(page).fill('128');
    await form(page).getByLabel(/備註|店名/).first().fill('午餐便當');
    const focused = await page.evaluate(() => document.activeElement?.id);
    await invite({ ledger: family, from: hua, to: testUser.email });
    await reread(page);
    await expect(page.getByRole('banner', { includeHidden: true }).getByRole('button', { name: '待處理，1 件', includeHidden: true })).toHaveCount(1);
    expect(await page.evaluate(() => document.activeElement?.id)).toBe(focused);
    await expect(amount(page)).toHaveValue('128');
    await expect(page.locator('[data-ui-toasts]').getByRole('status')).toHaveCount(0);
    await page.keyboard.press('Escape');
    await expect(form(page)).toHaveCount(0);
    await expect(card(page, 'offer')).toBeVisible();
  });

  test('正在看共用帳本而且只能看時，仍看得到寄給自己的邀請', async ({ authedPage: page, testUser, hua, family }) => {
    const club = await openLedger(hua, '登山社');
    try {
      await addMember(club.id, testUser, 'viewer');
      await invite({ ledger: family, from: hua, to: testUser.email });
      await page.addInitScript((id) => localStorage.setItem('assetpilot.active-ledger-id', id), club.id);
      await home(page);
      await expect(active(page)).toHaveValue(club.id);
      await expect(card(page, 'offer')).toContainText('「我們家」');
      await press(page, '晚點再說');
      await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
      await expect(bell(page)).toHaveAccessibleName('待處理，1 件');
    } finally {
      await removeLedger(club.id);
    }
  });

  test('沒有網路：看過的卡片留著，按加入會說什麼都沒有改；從來沒讀到過就不顯示，也不報錯', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await expect(card(page, 'offer')).toBeVisible();
    await page.context().setOffline(true);
    await press(page, '加入帳本');
    await expect(card(page, 'offer').getByRole('alert')).toContainText('現在沒有網路，什麼都沒有改');
    await page.context().setOffline(false);
    await press(page, '加入帳本');
    await press(page, '關閉');
    await expect(card(page)).toHaveCount(0);

    await page.route('**/api/ledgers/invitations', (route) => route.abort());
    await home(page);
    await expect(card(page)).toHaveCount(0);
    await expect(page.getByRole('main').getByRole('alert')).toHaveCount(0);
  });

  test('首頁的帳讀不到時，邀請照樣看得到', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await page.route('**/api/home', (route) => route.fulfill({ status: 500, json: {} }));
    await page.goto('/dashboard');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('可能是伺服器暫時沒有回應');
    await expect(card(page, 'offer')).toContainText('小華 邀請你一起記「我們家」');
  });

  test('加入時沒收到回應：卡片留著，重讀之後也還在，再按一次就進去，不會重複加入', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await page.route('**/api/ledgers/invitations/accept', async (route) => { await route.fetch(); await route.abort(); });
    await press(page, '加入帳本');
    await expect(card(page, 'offer').getByRole('alert')).toContainText('不確定有沒有加入。再按一次就好，不會重複加入。');
    // 其實已經加入了，伺服器的清單裡沒有這一份，卡片也不能自己不見。
    await reread(page);
    await expect(card(page, 'offer')).toBeVisible();
    await page.unroute('**/api/ledgers/invitations/accept');
    await press(page, '加入帳本');
    await expect(card(page, 'welcome')).toContainText('你加入「我們家」了');
    await expect(active(page)).toHaveValue(family.id);
  });

  test('按下去才發現剛被收回：說明留在原地，知道了才收起來', async ({ authedPage: page, testUser, hua, family }) => {
    const { id } = await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await expect(card(page, 'offer')).toBeVisible();
    await settle(id, 'revoked');
    await press(page, '加入帳本');
    await expect(card(page, 'gone')).toContainText('這個邀請不能用了');
    await expect(card(page, 'gone').getByRole('heading')).toBeFocused();
    await reread(page);
    await expect(card(page, 'gone')).toBeVisible();
    await press(page, '知道了');
    await expect(card(page)).toHaveCount(0);
    await expect(bell(page)).toHaveAccessibleName('待處理');
  });

  test('信箱還沒證明是本人的：一樣會提醒，說清楚怎麼證明，不透露是誰、哪一本', async ({ authedPage: page, testUser, hua, family }) => {
    await query('UPDATE users SET email_verified_at = 0 WHERE id = $1', [testUser.id]);
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const notice = card(page, 'unverified');
    await expect(notice).toContainText('有帳本邀請，先確認信箱是你的');
    await expect(notice).toContainText('點信裡的連結');
    await expect(notice).toContainText('用同一個信箱的 Google 或 Apple 再登入一次');
    await expect(page.getByRole('main')).not.toContainText(/小華|我們家/);
    await expect(bell(page)).toHaveAccessibleName('待處理，1 件');
    await press(page, '晚點再說');
    await expect(todo(page)).toContainText('有帳本邀請，先確認信箱是你的');
    await todo(page).getByRole('link', { name: /^看邀請/ }).click();
    await expect(notice.getByRole('heading')).toBeFocused();
    await press(page, '晚點再說');
    await expect(notice).toHaveCount(0);
    await bell(page).click();
    await dialog(page).getByRole('link', { name: /有帳本邀請，先確認信箱是你的/ }).click();
    await expect(notice.getByRole('heading')).toBeFocused();

    // 不用先登出。用 Passkey 登入證明不了信箱，會繞一圈回到同一張卡片，所以只給 Google 和 Apple。
    await page.route('**/api/config', (route) => route.fulfill({ json: { googleClientId: 'e2e-client', googleCodeFlow: true, appleWebEnabled: true, turnstileSiteKey: null, oauthRegistrationEnabled: true, publicRegistration: true, allowlistEnabled: false } }));
    await press(page, '重新登入');
    await expect(page).toHaveURL((to) => to.pathname === '/login' && to.searchParams.get('returnTo') === `${PAGE}?invited=1` && to.searchParams.get('renew') === '1');
    await expect(page.getByText('請用收到邀請的那個信箱登入。')).toBeVisible();
    await expect(page.getByRole('main').getByRole('button')).toHaveText([/Apple/, '使用 Google 登入']);
    await expect(page.getByText('第一次來')).toHaveCount(1); // 只剩收在「登不進去？」裡的那一條
    await confirmEmail(testUser);
    await page.goto(`${PAGE}?invited=1`);
    await expect(card(page, 'offer')).toContainText('小華 邀請你一起記「我們家」');
  });

  test('同一台裝置換人登入，不會看到上一個人的邀請，也不沿用他收起來的紀錄', async ({ authedPage: page, baseURL, testUser, hua, family }) => {
    const mei = await createE2ETestUser({ displayName: '小美' });
    try {
      await confirmEmail(mei);
      await invite({ ledger: family, from: hua, to: testUser.email });
      await home(page);
      await press(page, '晚點再說');
      await expect(todo(page)).toBeVisible();
      await page.context().addCookies([{ name: 'authToken', value: mei.token, url: baseURL }]);
      await home(page);
      await expect(bell(page)).toHaveAccessibleName('待處理');
      await expect(page.getByRole('main')).not.toContainText('我們家');
      await invite({ ledger: family, from: hua, to: mei.email });
      await home(page);
      await expect(card(page, 'offer')).toBeVisible();
      await page.context().addCookies([{ name: 'authToken', value: testUser.token, url: baseURL }]);
      await home(page);
      await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
      await expect(card(page)).toHaveCount(0);
    } finally {
      await deleteE2ETestUser(mei.id);
    }
  });
});

test.describe('從連結打開', () => {
  const visit = async (page: Page, token: string, state: string) => {
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(card(page).first()).toHaveAttribute('data-invite', state);
    await expect(card(page).first().getByRole('heading')).toBeFocused();
    return card(page).first();
  };

  test('信箱對：直接看到邀請，同一份不會出現兩次；加入後到那本帳的首頁', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    await visit(page, token, 'offer');
    await expect(page.getByRole('heading', { name: '我的帳本' })).toBeVisible();
    await expect(card(page)).toHaveCount(1);
    await press(page, '加入帳本');
    await expect(card(page, 'welcome')).toBeVisible();
    expect(url(page)).toBe('/dashboard');
    await expect(active(page)).toHaveValue(family.id);
  });

  test('讀取中先占住位置並報讀，按晚點再說會收起來、拿掉網址裡的參數', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    let release = () => {};
    const held = new Promise<void>((resolve) => { release = resolve; });
    await page.route('**/api/ledgers/invitations/preview', async (route) => { await held; await route.continue(); });
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(card(page, 'reading').getByRole('status')).toHaveText('正在讀取邀請…');
    release();
    await expect(card(page, 'offer')).toBeVisible();
    await press(page, '晚點再說');
    await expect(card(page)).toHaveCount(0);
    await expect(page).toHaveURL(new RegExp(`${PAGE}$`));
    await expect(page.locator('#ledger-list')).toBeFocused();
    // 首頁也不再展開，留在待處理。
    await home(page);
    await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
    await expect(card(page)).toHaveCount(0);
  });

  test('寄給別的信箱：說寄給誰、現在是誰，不說是哪一本；可以複製信箱請對方改邀請', async ({ context, authedPage: page, testUser, hua, family }) => {
    await context.grantPermissions(['clipboard-read', 'clipboard-write']);
    const { token } = await invite({ ledger: family, from: hua, to: 'xiaomei@example.com' });
    const note = await visit(page, token, 'wrong');
    await expect(note).toContainText(`邀請寄給 xi•••@example.com，你現在用 ${testUser.email} 登入。`);
    await expect(note).toContainText('請對方改邀請這個信箱');
    await expect(note).not.toContainText(/小華|我們家|隱藏我的電子郵件/);
    await press(page, '複製我的信箱');
    await expect(page.getByRole('status').filter({ hasText: '複製好了，貼給對方就可以' })).toBeVisible();
    expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(testUser.email);
    await press(page, '知道了');
    await expect(card(page)).toHaveCount(0);
    expect(url(page)).toBe(PAGE);
  });

  test('用 Apple 的轉寄信箱登入時，說明為什麼對不上', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: 'xiaomei@example.com' });
    await query('UPDATE users SET email = $2 WHERE id = $1', [testUser.id, `${testUser.id.slice(-12)}@privaterelay.appleid.com`]);
    await expect(await visit(page, token, 'wrong')).toContainText('你用 Apple 的「隱藏我的電子郵件」登入');
    await page.goto(`${PAGE}?invited=1`);
    await expect(card(page, 'none')).toContainText('你用 Apple 的「隱藏我的電子郵件」登入');
  });

  test('過期、收回各自說原因；收回後又寄過的，直接看到新的那一份', async ({ authedPage: page, testUser, hua, family }) => {
    const old = await invite({ ledger: family, from: hua, to: testUser.email, expiresIn: -DAY, sentAgo: 8 * DAY });
    const expired = await visit(page, old.token, 'expired');
    await expect(expired).toContainText('這個邀請過期了');
    await expect(expired).toContainText(/昨天 \d\d:\d\d 到期的。想加入「我們家」，請 小華 再邀請一次。/);
    await expect(expired.getByRole('button')).toHaveText(['知道了']);

    const first = await invite({ ledger: family, from: hua, to: testUser.email, sentAgo: HOUR });
    await settle(first.id, 'revoked');
    await expect(await visit(page, first.token, 'revoked')).toContainText('想加入「我們家」的話，先問問 小華。');
    await invite({ ledger: family, from: hua, to: testUser.email, role: 'viewer' });
    await expect(await visit(page, first.token, 'offer')).toContainText('你只能看，不能新增或修改');
    await expect(card(page)).toHaveCount(1);
  });

  test('已經是成員：直接打開那本帳的首頁', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    await addMember(family.id, testUser, 'editor');
    const note = await visit(page, token, 'already');
    await expect(note).toContainText('你已經在這本帳裡');
    await expect(note).toContainText('我們家');
    await press(page, '打開這本帳');
    await expect(active(page)).toHaveValue(family.id);
    expect(url(page)).toBe('/dashboard');
    // 不是剛加入，不用說明。
    await ready(page);
    await expect(card(page)).toHaveCount(0);
  });

  test('連結被切斷：說不用找連結，下面就是這個信箱的邀請', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await expect(await visit(page, 'abc123', 'broken')).toContainText('這個連結不完整');
    await expect(card(page, 'offer')).toContainText('小華 邀請你一起記「我們家」');
    await press(page, '知道了');
    await expect(card(page, 'broken')).toHaveCount(0);
    await expect(card(page, 'offer').getByRole('heading')).toBeFocused();
  });

  test('別人的邀請過期了：和不存在的連結一樣，只說不能用', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: 'someone@example.com', expiresIn: -HOUR });
    const texts: string[] = [];
    for (const link of [token, 'f'.repeat(64)]) texts.push(await (await visit(page, link, 'gone')).innerText());
    expect(texts[0]).toBe(texts[1]);
    expect(texts[0]).toContain('這個邀請不能用了');
    expect(testUser.email).not.toBe('someone@example.com');
  });

  test('擁有者傳的網址：有邀請就打開，沒有就說可能是另一個信箱；已經加入過的可以直接打開', async ({ authedPage: page, testUser, hua, family }) => {
    await page.goto(`${PAGE}?invited=1&openExternalBrowser=1`);
    const none = card(page, 'none');
    await expect(none).toContainText('這個信箱沒有等待中的邀請');
    await expect(none).toContainText(`你現在用 ${testUser.email} 登入。邀請可能寄到你的另一個信箱，或已經過期、被收回。`);
    await expect(none.getByRole('heading')).toBeFocused();
    await expect(none.getByRole('button')).toHaveText(['換帳號登入', '複製我的信箱', '知道了']);
    await press(page, '換帳號登入');
    await expect(page).toHaveURL((to) => to.pathname === '/login' && to.searchParams.get('returnTo') === `${PAGE}?invited=1`);

    // 剛才真的登出了，原本的登入不能再用。
    await page.context().addCookies([{ name: 'authToken', value: await createE2ELogin(testUser.id), url: new URL(page.url()).origin }]);
    const { id } = await invite({ ledger: family, from: hua, to: testUser.email });
    await page.goto(`${PAGE}?invited=1&openExternalBrowser=1`);
    await expect(card(page, 'offer').getByRole('heading')).toBeFocused();

    // 加入之後又點同一則訊息，多半是想打開來看。
    await query('UPDATE ledger_invitations SET accepted_at = $2 WHERE id = $1', [id, Date.now()]);
    await addMember(family.id, testUser, 'editor');
    await page.goto(`${PAGE}?invited=1&openExternalBrowser=1`);
    await expect(none).toContainText('你已經加入「我們家」了，直接打開就能用。');
    await press(page, '打開這本帳');
    await expect(active(page)).toHaveValue(family.id);
  });

  test('讀不到時可以再試一次，不說成過期', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    let answer: 'offline' | 429 | 500 | 'ok' = 'offline';
    const reply = (json: object) => ({ status: Number(answer), json });
    await page.route('**/api/ledgers/invitations/preview', (route) => answer === 'offline' ? route.abort() : answer === 'ok' ? route.continue() : route.fulfill(reply({ error: '請求過於頻繁，請稍後再試' })));
    const note = await visit(page, token, 'unread');
    await expect(note).toContainText('現在讀不到這個邀請。');
    for (const next of [429, 500] as const) {
      answer = next;
      await press(page, '再試一次');
      await expect(note).toContainText('現在讀不到這個邀請。');
    }
    answer = 'ok';
    await press(page, '再試一次');
    await expect(card(page, 'offer')).toBeVisible();

    await page.route('**/api/ledgers/invitations', (route) => route.abort());
    await page.goto(`${PAGE}?invited=1`);
    await expect(card(page, 'unread')).toContainText('現在讀不到這個邀請。');
    await page.unroute('**/api/ledgers/invitations');
    await press(page, '再試一次');
    await expect(card(page, 'offer')).toBeVisible();
  });

  test('伺服器還是舊版：照以前的說法，仍然可以加入，沒有拒絕', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    // 舊版沒有這兩個 API：一個回 HTML 的 404，一個回沒有內容的 405。
    await page.route('**/api/ledgers/invitations/preview', (route) => route.fulfill({ status: 404, contentType: 'text/html', body: '<!DOCTYPE html>' }));
    await page.route('**/api/ledgers/invitations', (route) => route.fulfill({ status: 405, body: '' }));
    const note = await visit(page, token, 'legacy');
    await expect(note).toContainText('有人邀請你一起記帳');
    await expect(note.getByRole('button')).toHaveText(['加入帳本', '先不要']);
    await bell(page).click();
    await expect(dialog(page).getByRole('status')).toHaveText('沒有要處理的事'); // 不是讀不到
    await page.keyboard.press('Escape');
    await press(page, '加入帳本');
    await expect(active(page)).toHaveValue(family.id);
    await expect(card(page, 'welcome')).toContainText('你加入「我們家」了');
  });
});

test.describe('登入頁', () => {
  const GOOGLE = { googleClientId: 'e2e-client', googleCodeFlow: true, turnstileSiteKey: null, oauthRegistrationEnabled: true, publicRegistration: true, allowlistEnabled: false };
  const FIRST = '第一次來，登入就會建立帳號';
  const config = (page: Page, extra: object = {}) => page.route('**/api/config', (route) => route.fulfill({ json: { ...GOOGLE, ...extra } }));
  const google = (page: Page, error: string) => Promise.all([
    page.route('https://accounts.google.com/**', (route) => route.fulfill({ contentType: 'text/javascript', body: `window.google = { accounts: { oauth2: { initCodeClient: (options) => ({ requestCode: () => options.callback({ code: 'e2e-code' }) }) } } };` })),
    page.route('**/api/auth/google', (route) => route.fulfill({ status: 403, json: { error } })),
  ]);
  const canRegister = (page: Page, can: boolean) => page.route('**/api/ledgers/invitations/preview', async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, json: { ...await response.json(), canRegister: can } });
  });

  test('從信裡來：說要用哪個信箱，不寫別人取的名字', async ({ page, hua, family }) => {
    await config(page, { appleWebEnabled: true });
    const { token } = await invite({ ledger: family, from: hua, to: 'xiaomei@example.com' });
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(page).toHaveURL(/\/login\?/);
    const main = page.getByRole('main');
    await expect(main).toContainText('請用 xi•••@example.com 登入，才能加入。');
    await expect(main).toContainText(`${FIRST}。用 Apple 登入時，不要選「隱藏我的電子郵件」，信箱才對得上。`);
    await expect(main).not.toContainText(/小華|我們家|xiaomei/);
  });

  test('擁有者傳的網址、不能用的連結：請用收到邀請的信箱，不說是哪一個', async ({ page, hua, family }) => {
    await config(page);
    const { token } = await invite({ ledger: family, from: hua, to: 'xiaomei@example.com', expiresIn: -HOUR });
    for (const path of [`${PAGE}?invited=1&openExternalBrowser=1`, `${PAGE}?invite=${token}`]) {
      await page.goto(path);
      await expect(page.getByText('請用收到邀請的那個信箱登入。')).toBeVisible();
      await expect(page.getByRole('main')).toContainText('首次使用支援註冊的登入方式，就會幫你建立帳號。');
    }
  });

  test('開著註冊名單時，不能說登入就會建立帳號；有邀請時照伺服器說的', async ({ page, hua, family, testUser }) => {
    const { token } = await invite({ ledger: family, from: hua, to: 'xiaomei@example.com' });
    expect(testUser.id).toBeTruthy();
    // 名單優先於公開註冊，兩個可能同時打開。
    await config(page, { appleWebEnabled: true, allowlistEnabled: true });
    const main = page.getByRole('main'), stuck = page.getByText('登不進去？', { exact: true });
    await page.goto('/login');
    await stuck.click();
    await expect(main).toContainText('請管理員先加入你的信箱');
    await expect(main).not.toContainText('就會幫你建立帳號');

    await canRegister(page, false);
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(main).toContainText('請用 xi•••@example.com 登入');
    await stuck.click();
    await expect(main).toContainText('請管理員先加入你的信箱');
    await expect(main).not.toContainText(FIRST);

    await page.unroute('**/api/ledgers/invitations/preview');
    await canRegister(page, true);
    await page.reload();
    await expect(main).toContainText(FIRST);
    await stuck.click();
    await expect(main).toContainText('就會幫你建立帳號');
  });

  test('信箱不在名單上：邀請還留著，說要請誰幫忙，不再說登入就會建立帳號', async ({ page, hua, family }) => {
    await config(page, { appleWebEnabled: true });
    await google(page, '此 Email 未被管理員允許註冊');
    const { token } = await invite({ ledger: family, from: hua, to: 'xiaomei@example.com' });
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(page.getByText(FIRST)).toBeVisible();
    await page.getByRole('button', { name: '使用 Google 登入' }).click();
    const problem = page.getByRole('alert').filter({ hasText: '這個信箱還不能註冊' });
    await expect(problem).toContainText('邀請還留著。把這個畫面傳給邀請你的人，請網站管理員開放你的信箱');
    await expect(page.getByText(FIRST)).toHaveCount(0);
  });

  const AGENTS = {
    line: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 Safari Line/14.8.0',
    other: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 [FBAN/FBIOS;FBAV/470.0.0.32.107]',
  };
  test.describe('在 LINE 裡打開', () => {
    test.use({ userAgent: AGENTS.line, viewport: PHONE });
    test('放一顆用瀏覽器打開，去的是同一頁；試過還在 LINE 裡，就教人自己從選單打開', async ({ page, testUser }, info) => {
      expect(testUser.id).toBeTruthy();
      await config(page);
      await page.goto(`${PAGE}?invited=1`);
      const note = page.locator('[data-in-app="line"]');
      await expect(note).toContainText('在 LINE 裡面可能登不進去');
      await expect(note).toContainText('邀請不會不見');
      await assertNoSeriousA11yViolations(page, info, 'login-line');
      const link = note.getByRole('link', { name: '用瀏覽器打開' });
      const to = new URL((await link.getAttribute('href'))!);
      expect([to.pathname, to.searchParams.get('returnTo'), to.searchParams.get('openExternalBrowser')]).toEqual(['/login', `${PAGE}?invited=1`, '1']);
      await link.click();
      await expect(note).toContainText('選「在瀏覽器中開啟」');
      await expect(link).toHaveCount(0);
      // 不是為了邀請來的，不提邀請。
      await page.goto('/login');
      await expect(note).toContainText('換成手機的瀏覽器就可以。');
      await expect(note).not.toContainText('邀請');
    });
  });
  test.describe('在 Facebook 裡打開', () => {
    test.use({ userAgent: AGENTS.other, viewport: PHONE });
    test('認不出開法，請對方從選單打開', async ({ page, testUser }) => {
      expect(testUser.id).toBeTruthy();
      await config(page);
      await page.goto(`${PAGE}?invited=1`);
      const note = page.locator('[data-in-app="other"]');
      await expect(note).toContainText('打開畫面上的選單，選「在瀏覽器中開啟」，再登入一次。邀請不會不見。');
      await expect(note.getByRole('link')).toHaveCount(0);
    });
  });
  test('一般的瀏覽器不提示', async ({ page, testUser }) => {
    expect(testUser.id).toBeTruthy();
    await config(page);
    await page.goto(`${PAGE}?invited=1`);
    await expect(page.getByText('請用收到邀請的那個信箱登入。')).toBeVisible();
    await expect(page.locator('[data-in-app]')).toHaveCount(0);
  });
});

test.describe('邀請的人', () => {
  /** 登入的人自己的共用帳本。 */
  const mine = async (page: Page, me: E2ETestUser, work: (ledger: { id: string; name: string }) => Promise<void>) => {
    const ledger = await openLedger(me, '我們家');
    try { await work(ledger); } finally { await removeLedger(ledger.id); }
  };
  const show = async (page: Page, id: string) => { await page.goto(`${PAGE}?ledger=${id}`); await expect(page.locator(`[data-ledger-detail="${id}"]`)).toBeVisible(); };
  const pending = (page: Page) => page.getByRole('region', { name: '等對方加入' });
  const address = (page: Page) => dialog(page).getByRole('textbox', { name: '對方的電子郵件' });
  const text = (page: Page) => dialog(page).getByRole('textbox', { name: '傳給對方的文字' });
  /** 測試伺服器沒有設定寄信，信寄出去的回應由測試代替。 */
  const answer = (page: Page, status: number, json: object) => page.route('**/api/ledgers/*/members', (route) => route.request().method() === 'POST' ? route.fulfill({ status, json }) : route.fallback());

  test('寄出以後同一個面板換成跟對方說一聲，複製的文字寫明信箱，不帶權杖', async ({ context, authedPage: page, testUser }) => {
    await context.grantPermissions(['clipboard-read', 'clipboard-write']);
    await mine(page, testUser, async ({ id }) => {
      await show(page, id);
      await answer(page, 201, { id: 'x', email: 'aunt@example.com', role: 'editor', expiresAt: Date.now() + 7 * DAY, mailed: true });
      await page.getByRole('button', { name: '邀請成員' }).click();
      await expect(dialog(page)).toContainText('用這個信箱登入 AssetPilot，也會直接看到邀請。七天內有效。');
      await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
      await expect(dialog(page).getByText('請寫對方的信箱')).toBeVisible();
      await address(page).fill('Aunt@example.com');
      await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
      await expect(dialog(page)).toHaveAccessibleName('邀請好了，跟對方說一聲');
      await expect(dialog(page)).toHaveAccessibleDescription('信寄到 aunt@example.com 了。對方用這個信箱登入就看得到邀請，不一定要點信。');
      await expect(dialog(page)).toBeFocused();
      await expect(dialog(page)).toContainText('只有用這個信箱登入的人能加入，轉傳出去也不會讓別人進來。');
      await expect(dialog(page).getByRole('link', { name: '用 LINE 傳' })).toHaveCount(0); // 電腦的 LINE 不認得這個網址

      await dialog(page).getByRole('button', { name: '複製文字' }).click();
      await expect(dialog(page).getByRole('status').filter({ hasText: '複製好了，貼給對方就可以' })).toBeVisible();
      const copied = await page.evaluate(() => navigator.clipboard.readText());
      expect(copied).toBe(`我在 AssetPilot 邀請你一起記「我們家」。用 aunt@example.com 登入，就會看到邀請：\n${new URL(page.url()).origin}${PAGE}?invited=1&openExternalBrowser=1`);
      expect(copied).not.toMatch(/[a-f0-9]{64}/i);
      await dialog(page).getByRole('button', { name: '完成' }).click();
      await expect(dialog(page)).toHaveCount(0);
      await expect(page.getByRole('button', { name: '邀請成員' })).toBeFocused();
    });
  });

  test('信沒有寄出：邀請留著，明說要自己傳；再邀請同一個人會先填好', async ({ authedPage: page, testUser }) => {
    await mine(page, testUser, async ({ id }) => {
      await show(page, id);
      await page.getByRole('button', { name: '邀請成員' }).click();
      await address(page).fill('aunt@example.com');
      await dialog(page).getByRole('radio', { name: /^只能看/ }).check();
      await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
      await expect(dialog(page)).toContainText('邀請建立好了，但信沒有寄出去。對方用 aunt@example.com 登入還是看得到，請把下面的文字傳給對方。');
      await expect(text(page)).toHaveValue(/用 aunt@example\.com 登入/);
      await dialog(page).getByRole('button', { name: '完成' }).click();
      await expect(pending(page)).toContainText(/只能看・\d+ 月 \d+ 日 \d\d:\d\d 到期/);
      const [row] = await query<{ id: string }>('SELECT id FROM ledger_invitations WHERE ledger_id = $1 AND revoked_at = 0', [id]);

      // 過期、對方不加入的排在等待中的後面，再邀請一次時信箱和權限都填好了。
      await invite({ ledger: { id }, from: testUser, to: 'zed@example.com' });
      await settle(row.id, 'expired');
      const no = await invite({ ledger: { id }, from: testUser, to: 'no@example.com', sentAgo: HOUR });
      await settle(no.id, 'declined');
      await page.reload();
      await expect(pending(page).getByRole('listitem')).toHaveText([/^zed@example\.com可編輯・.*到期再提醒收回$/, /^aunt@example\.com只能看・今天 \d\d:\d\d 過期了再邀請一次$/, /^no@example\.com可編輯・對方選擇不加入再邀請一次$/]);
      await expect(pending(page)).toContainText('過期、對方沒有加入的，會在這裡留 30 天。');
      await pending(page).getByRole('button', { name: '再邀請一次：aunt@example.com' }).click();
      await expect(address(page)).toHaveValue('aunt@example.com');
      await expect(dialog(page).getByRole('radio', { name: /^只能看/ })).toBeChecked();
      await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
      await dialog(page).getByRole('button', { name: '完成' }).click();
      await expect(pending(page)).not.toContainText('過期了');
      await expect(pending(page).getByRole('button', { name: '再提醒 aunt@example.com' })).toBeVisible();
    });
  });

  test('再提醒：把同一段文字再傳一次，也可以再寄一次信', async ({ authedPage: page, testUser }) => {
    await mine(page, testUser, async (ledger) => {
      await invite({ ledger, from: testUser, to: 'aunt@example.com', sentAgo: 3 * DAY, expiresIn: 4 * DAY });
      await show(page, ledger.id);
      await pending(page).getByRole('button', { name: '再提醒 aunt@example.com' }).click();
      await expect(dialog(page)).toHaveAccessibleName('再提醒對方一次');
      await expect(dialog(page)).toContainText('對方用 aunt@example.com 登入，就會看到邀請。');
      await expect(text(page)).toHaveValue(/「我們家」/);
      const again = dialog(page).getByRole('button', { name: '再寄一次信' });
      await again.click();
      await expect(dialog(page).getByRole('alert')).toContainText('信沒有寄出去');
      await answer(page, 201, { id: 'x', email: 'aunt@example.com', role: 'editor', expiresAt: 0, mailed: true });
      await again.click();
      await expect(dialog(page).getByRole('status').filter({ hasText: '邀請寄給 aunt@example.com 了' })).toBeVisible();
      await expect(dialog(page).getByRole('alert')).toHaveCount(0);
      await page.unroute('**/api/ledgers/*/members');
      await answer(page, 429, { error: '今天已經邀請這個信箱好幾次了，請明天再試', code: 'invitation_too_soon' });
      await again.click();
      await expect(dialog(page).getByRole('alert')).toContainText('明天再寄。急的話，把文字複製起來自己傳。');
    });
  });

  test('太頻繁、已經是成員、沒收到回應，各自說明，填好的內容都還在', async ({ authedPage: page, testUser, hua }) => {
    await mine(page, testUser, async (ledger) => {
      await addMember(ledger.id, hua, 'editor', 30 * DAY);
      await invite({ ledger, from: testUser, to: 'aunt@example.com' });
      await show(page, ledger.id);
      await expect(pending(page)).toContainText('aunt@example.com');
      await page.getByRole('button', { name: '邀請成員' }).click();
      const send = dialog(page).getByRole('button', { name: /^(寄出邀請|再試一次)$/ });
      await address(page).fill(hua.email);
      await send.click();
      await expect(dialog(page).getByRole('alert')).toContainText('此電子郵件已是帳本成員');
      await expect(address(page)).toHaveValue(hua.email);
      await address(page).fill(testUser.email);
      await expect(dialog(page).getByRole('alert')).toHaveCount(0); // 改了信箱，上一個錯誤就不算了
      await send.click();
      await expect(dialog(page).getByRole('alert')).toContainText('你已是此帳本的成員');

      await answer(page, 429, { error: '今天已經邀請這個信箱好幾次了，請明天再試', code: 'invitation_too_soon' });
      await address(page).fill('new@example.com');
      await send.click();
      // 沒有還有效的邀請，傳文字給對方也看不到，不能叫他自己傳。
      await expect(dialog(page).getByRole('alert')).toContainText('請明天再試');
      await expect(text(page)).toHaveCount(0);
      await address(page).fill('aunt@example.com');
      await send.click();
      await expect(dialog(page).getByRole('alert')).toContainText('急的話，把文字複製起來自己傳');
      await expect(text(page)).toHaveValue(/用 aunt@example\.com 登入/);
      await expect(dialog(page).getByRole('button', { name: '複製文字' })).toBeInViewport();

      await page.unroute('**/api/ledgers/*/members');
      await page.route('**/api/ledgers/*/members', async (route) => { if (route.request().method() !== 'POST') return route.fallback(); await route.fetch(); await route.abort(); });
      await address(page).fill('lost@example.com');
      await send.click();
      await expect(dialog(page).getByRole('alert')).toContainText('不確定有沒有邀請成功。「等對方加入」裡有這個信箱，就是好了。');
      await expect(send).toHaveText('再試一次');
      await dialog(page).getByRole('button', { name: '取消' }).click();
      await expect(pending(page)).toContainText('lost@example.com');
    });
  });

  test.describe('手機', () => {
    test.use({ viewport: PHONE, hasTouch: true, isMobile: true, userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1' });
    test('用 LINE 傳、用系統的分享傳，內容都是同一段文字；換到第二步時面板貼齊畫面下緣', async ({ authedPage: page, testUser }) => {
      await page.addInitScript(() => { (window as any).shared = []; navigator.share = async (data) => { (window as any).shared.push(data); if ((window as any).cancel) throw new DOMException('', 'AbortError'); }; });
      await mine(page, testUser, async ({ id }) => {
        await show(page, id);
        await page.getByRole('button', { name: '邀請成員' }).tap();
        await address(page).fill('aunt@example.com');
        await dialog(page).getByRole('button', { name: '寄出邀請' }).tap();
        const message = await text(page).inputValue();
        await settled(page);
        const bottom = await dialog(page).getByRole('button', { name: '完成' }).evaluate((node) => window.innerHeight - node.getBoundingClientRect().bottom);
        expect(bottom, '下面沒有多出來的空白').toBeLessThan(24);

        const line = dialog(page).getByRole('link', { name: '用 LINE 傳' });
        const href = new URL((await line.getAttribute('href'))!);
        expect([href.origin + href.pathname, href.searchParams.get('text')]).toEqual(['https://line.me/R/share', message]);
        await expect(line).toHaveAttribute('target', '_blank'); // 沒有裝 LINE 時，這一頁還在

        const other = dialog(page).getByRole('button', { name: '用別的方式傳' });
        await other.tap();
        await page.evaluate(() => { (window as any).cancel = true; });
        await other.tap();
        await expect.poll(() => page.evaluate(() => (window as any).shared)).toEqual([{ text: message }, { text: message }]);
        // 自己關掉分享選單，不是失敗，也不會偷偷複製。
        await expect(dialog(page).getByRole('status').filter({ hasText: '複製好了' })).toHaveCount(0);
      });
    });
  });

  test('有人加入時首頁說一次，看過就不再出現；點了直接看那本帳有誰', async ({ authedPage: page, testUser, hua }) => {
    await mine(page, testUser, async (ledger) => {
      const { token } = await invite({ ledger, from: testUser, to: hua.email });
      await callAs(hua, 'POST', '/api/ledgers/invitations/accept', { token });
      await home(page);
      const line = card(page, 'joins');
      await expect(line).toHaveText('小華 加入「我們家」了');
      await expect(bell(page)).toHaveAccessibleName('待處理'); // 不是要處理的事
      // 一閃而過不算看過。
      await page.goto('/finance/accounts');
      await home(page);
      await expect(line).toBeVisible();
      await expect.poll(() => page.evaluate((id) => localStorage.getItem(`assetpilot:invites:${id}`) ?? '', testUser.id)).toContain(ledger.id);
      await expect(line).toBeVisible(); // 記下來之後，這一次還留著
      await line.getByRole('link').click();
      await expect(page.locator(`[data-ledger-detail="${ledger.id}"]`)).toBeVisible();
      await expect(page.getByRole('region', { name: '成員', exact: true })).toContainText('小華');
      await page.goBack();
      await ready(page);
      await expect(card(page)).toHaveCount(0);

      await page.evaluate(() => localStorage.clear());
      await home(page);
      await line.getByRole('button', { name: '關閉' }).click();
      await expect(line).toHaveCount(0);
      await home(page);
      await expect(card(page)).toHaveCount(0);
    });
  });

  test('建立共用帳本：先說會放好哪些東西，真的有分類和現金帳戶', async ({ authedPage: page, testUser }) => {
    await page.goto(PAGE);
    await page.getByRole('button', { name: '建立共用帳本' }).click();
    await expect(dialog(page)).toContainText('會先放好常用分類和「現金」帳戶。你個人帳本裡的帳不會搬過去。');
    await dialog(page).getByRole('textbox', { name: '帳本名稱' }).fill('新家');
    await dialog(page).getByRole('button', { name: '建立帳本' }).click();
    await expect(page.getByRole('status').filter({ hasText: '共用帳本建立好了' })).toBeVisible();
    const [{ id }] = await query<{ id: string }>('SELECT id FROM financial_ledgers WHERE owner_user_id = $1 AND is_shared = 1', [testUser.id]);
    try {
      await page.goto('/finance/accounts');
      await expect(page.getByRole('main').getByText('現金', { exact: true }).first()).toBeVisible();
    } finally {
      await removeLedger(id);
    }
  });
});

test.describe('版面與無障礙', () => {
  const LONG = '我們一家五口加上爺爺奶奶外公外婆還有寵物的日常開銷與每年一次環島旅行基金共用帳本第二版還沒有整理好先將就著用下去吧';
  const scan = async (page: Page, info: TestInfo, label: string) => { await assertNoSeriousA11yViolations(page, info, label); expect(await sideways(page), label).toBeLessThanOrEqual(0); };

  for (const theme of ['light', 'dark'] as const) {
    test(`每一種卡片都通過檢查，320 寬不用左右捲（${theme}）`, async ({ authedPage: page, testUser, hua, family }, info) => {
      test.setTimeout(90_000);
      await forceTheme(page, theme);
      await page.setViewportSize({ width: 320, height: 640 });
      const { id, token } = await invite({ ledger: family, from: hua, to: testUser.email });
      await home(page);
      await scan(page, info, `home-offer-${theme}`);
      await page.getByRole('button', { name: /^拒絕/ }).click();
      await scan(page, info, `decline-${theme}`);
      await page.keyboard.press('Escape');
      await press(page, '晚點再說');
      await expect(todo(page)).toBeVisible();
      await scan(page, info, `home-todo-${theme}`);
      await bell(page).click();
      await scan(page, info, `bell-${theme}`);

      const wrong = await invite({ ledger: family, from: hua, to: 'someone@example.com' });
      for (const [link, state] of [[token, 'offer'], [wrong.token, 'wrong'], ['abc', 'broken'], ['f'.repeat(64), 'gone']]) {
        await page.goto(`${PAGE}?invite=${link}`);
        await expect(card(page, state)).toBeVisible();
        await expect(page.getByRole('heading', { name: '我的帳本' })).toBeVisible();
        await scan(page, info, `${state}-${theme}`);
      }
      await callAs(testUser, 'POST', '/api/ledgers/invitations/accept', { invitationId: id });
      await page.goto(`${PAGE}?invited=1`);
      await expect(card(page, 'none')).toBeVisible();
      await scan(page, info, `none-${theme}`);
      await press(page, '打開這本帳');
      await ready(page);
      await page.evaluate((ledgerId) => sessionStorage.setItem('assetpilot:joined-ledger', JSON.stringify({ ledgerId, ledgerName: '我們家', role: 'editor' })), family.id);
      await page.reload();
      await expect(card(page, 'welcome')).toBeVisible();
      await scan(page, info, `welcome-${theme}`);
    });

    test(`邀請的人這一側的面板通過檢查（${theme}）`, async ({ authedPage: page, testUser, hua }, info) => {
      await forceTheme(page, theme);
      await page.setViewportSize({ width: 320, height: 640 });
      const ledger = await openLedger(testUser, '我們家');
      try {
        const { token } = await invite({ ledger, from: testUser, to: hua.email });
        await callAs(hua, 'POST', '/api/ledgers/invitations/accept', { token });
        await invite({ ledger, from: testUser, to: 'aunt@example.com' });
        await settle((await invite({ ledger, from: testUser, to: 'no@example.com' })).id, 'declined');
        await home(page);
        await expect(card(page, 'joins')).toBeVisible();
        await scan(page, info, `joins-${theme}`);
        await page.goto(`${PAGE}?ledger=${ledger.id}`);
        await expect(page.getByRole('button', { name: '再邀請一次：no@example.com' })).toBeVisible();
        await scan(page, info, `pending-${theme}`);
        await page.getByRole('button', { name: '再提醒 aunt@example.com' }).click();
        await scan(page, info, `remind-${theme}`);
        await dialog(page).getByRole('button', { name: '完成' }).click();
        await page.getByRole('button', { name: '邀請成員' }).click();
        await dialog(page).getByRole('textbox', { name: '對方的電子郵件' }).fill('new@example.com');
        await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
        await expect(dialog(page)).toHaveAccessibleName('邀請好了，跟對方說一聲');
        await scan(page, info, `sent-${theme}`);
      } finally {
        await removeLedger(ledger.id);
      }
    });
  }

  test('名稱很長、字級兩倍、320 寬：換行，不切掉也不撐寬，按鈕都按得到', async ({ authedPage: page, testUser, hua, family }) => {
    await page.addInitScript(() => document.addEventListener('DOMContentLoaded', () => { document.documentElement.style.fontSize = '200%'; }));
    await page.setViewportSize({ width: 320, height: 640 });
    const name = 'Alexandria-Catherine-Wolfeschlegelsteinhausenbergerdorff-小華'.slice(0, 64);
    await query('UPDATE users SET display_name = $2 WHERE id = $1', [hua.id, name]);
    await query('UPDATE financial_ledgers SET name = $2 WHERE id = $1', [family.id, LONG]);
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const whole = async (state: string) => {
      const box = card(page, state);
      await expect(box).toContainText(LONG);
      expect(await sideways(page)).toBeLessThanOrEqual(0);
      const cut = await box.evaluate((node) => [node, ...node.querySelectorAll('h2, p, button, a')].filter((item) => {
        const { left, right } = item.getBoundingClientRect(), edge = node.getBoundingClientRect();
        return item.scrollWidth > item.clientWidth + 1 || left < edge.left - 1 || right > edge.right + 1;
      }).map((item) => item.textContent?.slice(0, 20)));
      expect(cut).toEqual([]);
      for (const button of await box.getByRole('button').all()) { const size = (await button.boundingBox())!; expect(Math.min(size.width, size.height)).toBeGreaterThanOrEqual(44); }
    };
    await whole('offer');
    await expect(card(page, 'offer')).toContainText(name);
    await bell(page).click();
    await expect(dialog(page)).toContainText(LONG);
    expect(await dialog(page).evaluate((node) => node.scrollWidth - node.clientWidth)).toBeLessThanOrEqual(0);
    await page.keyboard.press('Escape');
    await press(page, '晚點再說');
    await expect(todo(page)).toContainText(LONG);
    expect(await sideways(page)).toBeLessThanOrEqual(0);
    await page.locator('[data-ui-toasts]').getByRole('button', { name: '關閉' }).click(); // 滑鼠停在上面，通知不會自己消失
    await todo(page).getByRole('link', { name: /^看邀請/ }).click();
    await whole('offer');
    await press(page, '加入帳本');
    await expect(card(page, 'welcome')).toBeVisible();
    await whole('welcome');
  });

  test('只用鍵盤：走得完拒絕，也走得完加入', async ({ authedPage: page, testUser, hua, family }) => {
    const club = await openLedger(hua, '登山社');
    try {
      await invite({ ledger: family, from: hua, to: testUser.email, sentAgo: HOUR });
      await invite({ ledger: club, from: hua, to: testUser.email });
      await home(page);
      await card(page, 'offer').getByRole('heading').focus();
      const tab = async (name: string) => { await page.keyboard.press('Tab'); await expect(page.locator(':focus')).toHaveAccessibleName(name); };
      for (const name of ['加入帳本', '晚點再說', '拒絕「登山社」的邀請']) await tab(name);
      await page.keyboard.press('Enter');
      await expect(dialog(page).getByRole('button', { name: '先不要' })).toBeFocused();
      await page.keyboard.press('Escape');
      await expect(card(page).getByRole('button', { name: '拒絕「登山社」的邀請' })).toBeFocused();
      await page.keyboard.press('Enter');
      await expect(dialog(page).getByRole('button', { name: '先不要' })).toBeFocused();
      await tab('拒絕邀請');
      await page.keyboard.press('Enter');
      // 卡片換成下一個邀請，焦點也接過去，不會回到頁面最上面。
      await expect(card(page, 'offer').getByRole('heading', { name: '小華 邀請你一起記「我們家」' })).toBeFocused();
      await tab('加入帳本');
      await page.keyboard.press('Enter');
      await expect(card(page, 'welcome').getByRole('heading')).toBeFocused();
      await expect(active(page)).toHaveValue(family.id);
    } finally {
      await removeLedger(club.id);
    }
  });

  test('動作：後來才出現的卡片淡入，收起時下面的滑上來、待處理那一列亮一下；減少動態時直接換好', async ({ authedPage: page, testUser, hua, family }) => {
    for (const reducedMotion of ['no-preference', 'reduce'] as const) {
      await page.emulateMedia({ reducedMotion });
      await recordMotion(page);
      await home(page);
      await query('DELETE FROM ledger_invitations WHERE ledger_id = $1', [family.id]);
      await reread(page);
      await expect(card(page)).toHaveCount(0);
      await forget(page);
      await invite({ ledger: family, from: hua, to: testUser.email });
      await reread(page);
      await expect(card(page, 'offer')).toBeVisible();
      const moves = reducedMotion === 'reduce' ? 0 : 1;
      expect((await played(page, 'invite')).length).toBe(moves);
      await forget(page);
      await press(page, '晚點再說');
      await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
      expect((await played(page, 'leave')).map(({ duration }) => duration)).toEqual(moves ? [150] : []);
      expect((await played(page, 'move')).length > 0).toBe(moves === 1);
      // 沒有位移的標示，減少動態時也要有。
      expect((await played(page, 'glow')).map(({ row }) => row)).toEqual(['todo:invites']);
    }
  });

  test('隱藏金額時，加入後的首頁和卡片都不會露出數字', async ({ authedPage: page, testUser, hua, family }) => {
    await callAs(hua, 'GET', '/api/accounts');
    const owner = (await query<{ data_owner_id: string }>('SELECT data_owner_id FROM financial_ledgers WHERE id = $1', [family.id]))[0].data_owner_id;
    await query('UPDATE accounts SET initial_balance = 87654 WHERE user_id = $1', [owner]);
    await invite({ ledger: family, from: hua, to: testUser.email });
    await page.addInitScript(() => { const seen: string[] = []; (window as any).leaks = seen; document.addEventListener('DOMContentLoaded', () => new MutationObserver(() => { if (/87,?654/.test(document.body.innerText)) seen.push(document.body.innerText.slice(0, 80)); }).observe(document.body, { subtree: true, childList: true, characterData: true })); });
    await home(page);
    await page.getByRole('button', { name: '隱藏金額' }).click();
    await press(page, '加入帳本');
    await expect(card(page, 'welcome')).toBeVisible();
    await ready(page);
    await expect(page.getByRole('button', { name: '隱藏金額' })).toHaveAttribute('aria-pressed', 'true');
    await page.waitForLoadState('networkidle');
    expect(await page.evaluate(() => (window as any).leaks)).toEqual([]);
    await page.getByRole('button', { name: '隱藏金額' }).click();
    await expect(page.getByRole('main').getByText('87,654').first()).toBeVisible(); // 對照：打開就看得到
  });
});

test.describe('網路慢或做到一半', () => {
  /** 加入的回應先扣住，叫它走才走。 */
  const slowJoin = async (page: Page) => {
    let go = () => {};
    const gate = new Promise<void>((resolve) => { go = resolve; });
    await page.route('**/api/ledgers/invitations/accept', async (route) => { const response = await route.fetch(); await gate; await route.fulfill({ response }); });
    return go;
  };
  const toast = (page: Page) => page.locator('[data-ui-toasts]');

  test('加入還沒完成就去記一筆：表單留著，記進原本的個人帳本', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const go = await slowJoin(page);
    await press(page, '加入帳本');
    await openHere(page);
    await amount(page).fill('1280');
    go();
    await expect(toast(page)).toContainText('你加入「我們家」了');
    expect(await roles(family.id)).toEqual({ [hua.id]: 'owner', [testUser.id]: 'editor' });
    // 沒有被帶走，也沒有換帳本。
    await expect(amount(page)).toHaveValue('1,280');
    await expect(form(page).getByTestId('to-ledger')).toHaveCount(0);
    await pickAnyCategory(form(page));
    await saveButton(form(page)).click();
    await expect(form(page)).toHaveCount(0);
    const rows = await query('SELECT user_id FROM transactions WHERE amount = 1280 AND user_id IN ($1, (SELECT data_owner_id FROM financial_ledgers WHERE id = $2))', [testUser.id, family.id]);
    expect(rows).toEqual([{ user_id: testUser.id }]);
    // 卡片換成已經加入，想看再自己打開。
    await expect(card(page, 'already')).toContainText('我們家');
    await expect(card(page, 'offer')).toHaveCount(0);
    await card(page, 'already').getByRole('button', { name: '打開這本帳' }).click();
    await expect(card(page, 'welcome')).toContainText('你加入「我們家」了');
    await expect(active(page)).toHaveValue(family.id);
  });

  test('手機也一樣：正在用數字鍵盤打金額，不會被清掉或換帳本', async ({ authedPage: page, testUser, hua, family }) => {
    await page.setViewportSize(PHONE);
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const go = await slowJoin(page);
    await press(page, '加入帳本');
    await page.getByRole('navigation').getByRole('button', { name: '記一筆' }).click();
    const sheet = form(page);
    for (const digit of ['1', '2', '8']) await sheet.getByRole('button', { name: digit, exact: true }).click();
    go();
    await expect(toast(page)).toContainText('你加入「我們家」了');
    await expect(amount(page)).toHaveValue('128');
    await expect(sheet.getByTestId('to-ledger')).toHaveCount(0);
    expect(await page.evaluate(() => localStorage.getItem('assetpilot.active-ledger-id'))).not.toBe(family.id);
  });

  test('加入還沒完成就換到別頁：不把人帶走，從通知打開那本帳', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const go = await slowJoin(page);
    await press(page, '加入帳本');
    await page.getByRole('navigation').getByRole('link', { name: '帳戶' }).first().click();
    await expect(page).toHaveURL(/\/finance\/accounts/);
    go();
    await expect(toast(page)).toContainText('你加入「我們家」了');
    await expect(page).toHaveURL(/\/finance\/accounts/);
    await expect(active(page)).toHaveValue(/^personal:/);
    await expect(bell(page)).toHaveAccessibleName('待處理');
    await toast(page).getByRole('button', { name: '打開這本帳' }).click();
    await expect(card(page, 'welcome')).toBeVisible();
    await expect(active(page)).toHaveValue(family.id);
  });

  test('打開表單以後換了帳本：沒記完的內容留在原本那一本', async ({ authedPage: page, testUser, family }) => {
    await addMember(family.id, testUser, 'editor');
    await home(page);
    const personal = await active(page).inputValue();
    await openHere(page);
    await amount(page).fill('1280');
    await page.evaluate((id) => { localStorage.setItem('assetpilot.active-ledger-id', id); location.reload(); }, family.id);
    await ready(page);
    await expect(active(page)).toHaveValue(family.id);
    await openHere(page);
    await expect(form(page).getByTestId('to-ledger')).toHaveText('記到我們家');
    await expect(form(page).getByText(/接續/)).toHaveCount(0);
    await page.keyboard.press('Escape');
    await active(page).selectOption(personal);
    await ready(page);
    await openHere(page);
    await expect(form(page).getByText(/接續/).first()).toBeVisible();
  });

  test('還有沒送出去的帳：換帳號以前先問，登出也一樣；換不了會說', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: 'someone@example.com' });
    await page.route('**/api/transactions', (route) => (route.request().method() === 'POST' ? route.abort() : route.continue()));
    await home(page);
    await openHere(page);
    await amount(page).fill('987');
    await pickAnyCategory(form(page));
    await saveButton(form(page)).click();
    await expect(form(page)).toHaveCount(0);
    const waiting = () => page.evaluate((id) => JSON.parse(localStorage.getItem(`assetpilot.offlineQueue.v2.${id}`) ?? localStorage.getItem(Object.keys(localStorage).find((key) => key.startsWith('assetpilot.offlineQueue.') && key.endsWith(id)) ?? '') ?? '[]'), testUser.id);
    expect(JSON.stringify(await waiting())).toContain('987');

    await page.goto(`${PAGE}?invite=${token}`);
    await press(page, '換帳號登入');
    await expect(dialog(page)).toContainText('還有 1 筆帳沒有送出去');
    await expect(dialog(page)).toContainText('換別人在這台裝置登入，這幾筆就會不見');
    await dialog(page).getByRole('button', { name: '先不要' }).click();
    await expect(dialog(page)).toHaveCount(0);
    expect(url(page)).toBe(`${PAGE}?invite=${token}`);

    // 伺服器沒有登出成功：留在原地，說清楚。
    await page.route('**/api/auth/logout', (route) => route.abort());
    await press(page, '換帳號登入');
    await dialog(page).getByRole('button', { name: '換帳號登入' }).click();
    await expect(dialog(page).getByRole('alert')).toContainText('沒有登出');
    await dialog(page).getByRole('button', { name: '先不要' }).click();
    await page.unroute('**/api/auth/logout');

    // 頁面一打開就按，還沒向伺服器確認是誰也要問。
    let confirmed = () => {};
    const gate = new Promise<void>((resolve) => { confirmed = resolve; });
    await page.route('**/api/users/me', async (route) => { await gate; await route.continue(); });
    await page.goto('/settings/account');
    await page.getByRole('main').getByRole('button', { name: '登出', exact: true }).click();
    await expect(dialog(page)).toContainText('還有 1 筆帳沒有送出去');
    confirmed();
    await dialog(page).getByRole('button', { name: '登出', exact: true }).click();
    await expect(page).toHaveURL(/\/login$/);
    expect(JSON.stringify(await waiting())).toContain('987'); // 同一個人登入回來還在
  });

  test('沒有沒送出的帳就直接換帳號；換不了留在原地說明', async ({ authedPage: page, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: 'someone@example.com' });
    await page.goto(`${PAGE}?invite=${token}`);
    await page.route('**/api/auth/logout', (route) => route.abort());
    await press(page, '換帳號登入');
    await expect(card(page, 'wrong').getByRole('alert')).toContainText('沒有登出。請確認網路，再試一次。');
    await page.unroute('**/api/auth/logout');
    await press(page, '換帳號登入');
    await expect(page).toHaveURL(/\/login\?returnTo=/);
  });

  test('加入了但瀏覽器不給存、換不過去：說加入了，不會一直轉', async ({ authedPage: page, testUser, hua, family }) => {
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await page.evaluate(() => { const set = Storage.prototype.setItem; Storage.prototype.setItem = function (key: string, value: string) { if (key === 'assetpilot.active-ledger-id') throw new Error('不給存'); set.call(this, key, value); }; });
    await press(page, '加入帳本');
    await expect(toast(page)).toContainText('你加入「我們家」了');
    await expect(card(page, 'already')).toContainText('我們家');
  });

  test('拒絕時對方早就收回了：當成拒絕好了，不說失敗', async ({ authedPage: page, testUser, hua, family }) => {
    const { id } = await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    await press(page, '拒絕「我們家」的邀請');
    await settle(id, 'revoked');
    await dialog(page).getByRole('button', { name: '拒絕邀請' }).click();
    await expect(toast(page)).toContainText('已拒絕「我們家」的邀請');
    await expect(card(page)).toHaveCount(0);
  });
});

test.describe('不會按錯、看錯', () => {
  for (const gap of [120, 260, 360]) test(`「晚點再說」連按兩下，不會打開移上來的那一筆（隔 ${gap} 毫秒）`, async ({ authedPage: page, testUser, hua, family }) => {
    await page.setViewportSize(PHONE);
    const today = await page.evaluate(() => new Date().toLocaleDateString('sv', { timeZone: 'Asia/Taipei' }));
    await query("UPDATE users SET created_at = '2026-01-01' WHERE id = $1", [testUser.id]); // 不是新帳號，下面馬上就是數字和最近交易
    for (let i = 0; i < 6; i += 1) await createE2ETransaction(testUser.id, { amount: 100 + i, date: today, note: `午餐${i}` });
    await invite({ ledger: family, from: hua, to: testUser.email });
    await home(page);
    const button = card(page).getByRole('button', { name: '晚點再說' });
    await button.scrollIntoViewIfNeeded();
    await settled(page);
    const { x, y, width, height } = (await button.boundingBox())!, at = [x + width / 2, y + height / 2] as const;
    await page.evaluate(() => { (window as any).arrived = 0; document.addEventListener('click', () => { (window as any).arrived += 1; }, true); });
    const arrived = () => page.evaluate(() => (window as any).arrived as number);
    await page.mouse.click(...at);
    await page.waitForTimeout(gap);
    await page.mouse.click(...at);
    expect(await arrived()).toBe(1);
    await expect(card(page)).toHaveCount(0);
    expect(url(page)).toBe('/dashboard');
    await expect(dialog(page)).toHaveCount(0);
    // 按別的地方馬上就有反應；同一個地方過一下也照常按得到。
    await page.mouse.click(at[0], at[1] - 80);
    expect(await arrived()).toBe(2);
    await page.waitForTimeout(700);
    await page.goto('/dashboard');
    await ready(page);
  });

  for (const size of [{ width: 700, height: 900 }, { width: 820, height: 1180 }, { width: 1280, height: 720 }]) test(`建立帳本後馬上邀請，通知不會蓋住「寄出邀請」 ${size.width}`, async ({ authedPage: page, testUser }) => {
    await page.setViewportSize(size);
    await page.goto(PAGE);
    await page.getByRole('button', { name: '建立共用帳本' }).click();
    await dialog(page).getByRole('textbox', { name: '帳本名稱' }).fill('我們家');
    await dialog(page).getByRole('button', { name: '建立帳本' }).click();
    await expect(page.locator('[data-ui-toasts]')).toContainText('共用帳本建立好了');
    try {
      await page.getByRole('button', { name: '邀請成員' }).click();
      await dialog(page).getByRole('textbox', { name: '對方的電子郵件' }).fill('mei@example.com');
      await settled(page);
      await expect(page.locator('.ui-toast')).toBeVisible();
      const over = await dialog(page).getByRole('button', { name: '寄出邀請' }).evaluate((send) => {
        const a = send.getBoundingClientRect(), b = document.querySelector('.ui-toast')!.getBoundingClientRect(), close = document.querySelector('[role="dialog"] header button')!.getBoundingClientRect();
        const hits = (r: DOMRect) => b.left < r.right && b.right > r.left && b.top < r.bottom && b.bottom > r.top;
        return { send: hits(a), close: hits(close), inside: b.left >= 0 && b.right <= innerWidth && b.top >= 0 && b.bottom <= innerHeight };
      });
      expect(over).toEqual({ send: false, close: false, inside: true });
    } finally {
      for (const { id } of await query<{ id: string }>('SELECT id FROM financial_ledgers WHERE owner_user_id = $1 AND is_shared = 1', [testUser.id])) await removeLedger(id);
    }
  });

  test('名稱裡會改變文字方向的字元拿掉，卡片和鈴鐺的句子不會亂掉', async ({ authedPage: page, testUser, hua, family }) => {
    await query('UPDATE users SET display_name = $2 WHERE id = $1', [hua.id, '小\u202e華\u2066']);
    await query('UPDATE financial_ledgers SET name = $2 WHERE id = $1', [family.id, '我們\u202e家']);
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email });
    const hidden = () => page.locator('body').evaluate((body) => /[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/.test(body.innerText));
    await home(page);
    await expect(card(page, 'offer').getByRole('heading')).toHaveText('小華 邀請你一起記「我們家」');
    await bell(page).click();
    await expect(dialog(page)).toContainText('小華 邀請你一起記「我們家」');
    expect(await hidden()).toBe(false);
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(card(page, 'offer').getByRole('heading')).toHaveText('小華 邀請你一起記「我們家」');

    // 加入以後的說明和左上角的帳本名稱，還有誰加入了我的帳本，也都一樣。
    const mine = await openLedger(testUser, '旅行\u2066團');
    try {
      const theirs = await invite({ ledger: mine, from: testUser, to: hua.email });
      await callAs(hua, 'POST', '/api/ledgers/invitations/accept', { token: theirs.token });
      await card(page, 'offer').getByRole('button', { name: '加入帳本' }).click();
      await expect(card(page, 'welcome').getByRole('heading')).toHaveText('你加入「我們家」了');
      await expect(page.locator('[data-invite="joins"]')).toContainText('小華 加入「旅行團」了');
      expect(await hidden()).toBe(false);
    } finally {
      await removeLedger(mine.id);
    }
  });

  test('卡片的程式還在下載時先留位置，載好時下面的內容不會再被往下推；載不到就列在待處理', async ({ authedPage: page, testUser, hua, family }) => {
    await page.setViewportSize(PHONE);
    await invite({ ledger: family, from: hua, to: testUser.email });
    let go = () => {};
    const gate = new Promise<void>((resolve) => { go = resolve; });
    const CARDS = '**/_next/static/chunks/**', isCards = (text: string) => text.includes('invite:welcome');
    await page.route(CARDS, async (route) => {
      const response = await route.fetch();
      if (isCards(await response.text())) await gate;
      await route.fulfill({ response });
    });
    await home(page);
    await expect(card(page, 'waiting')).toBeVisible();
    const below = page.locator('[data-home-start]'), before = (await below.boundingBox())!.y;
    go();
    await expect(card(page, 'offer')).toBeVisible();
    await settled(page);
    expect(Math.abs((await below.boundingBox())!.y - before)).toBeLessThan(48);

    await page.unroute(CARDS);
    await page.route(CARDS, async (route) => {
      const response = await route.fetch();
      if (isCards(await response.text())) await route.abort();
      else await route.fulfill({ response });
    });
    await home(page);
    await expect(todo(page)).toContainText('「我們家」的邀請還沒回覆');
    await expect(card(page)).toHaveCount(0);
  });

  test('複製不了時不說複製好了：信箱留在通知裡，要傳的文字先選起來', async ({ authedPage: page, testUser, hua, family }) => {
    await page.addInitScript(() => {
      Object.defineProperty(navigator, 'clipboard', { value: { writeText: () => Promise.reject(new Error('不給用')) } });
      document.execCommand = () => false;
    });
    const { token } = await invite({ ledger: family, from: hua, to: 'someone@example.com' });
    await page.goto(`${PAGE}?invite=${token}`);
    await press(page, '複製我的信箱');
    await expect(page.locator('[data-ui-toasts]')).toContainText(testUser.email);
    await expect(page.locator('[data-ui-toasts]')).not.toContainText('複製好了');

    const mine = await openLedger(testUser, '我們家');
    try {
      await page.goto(`${PAGE}?ledger=${mine.id}`);
      await page.getByRole('button', { name: '邀請成員' }).click();
      await dialog(page).getByRole('textbox', { name: '對方的電子郵件' }).fill('mei@example.com');
      await dialog(page).getByRole('button', { name: '寄出邀請' }).click();
      await dialog(page).getByRole('button', { name: '複製文字' }).click();
      await expect(dialog(page).getByRole('alert')).toBeVisible();
      await expect(dialog(page).getByText('複製好了')).toHaveCount(0);
      expect(await dialog(page).getByRole('textbox').evaluate((field: HTMLTextAreaElement) => field.selectionEnd - field.selectionStart === field.value.length)).toBe(true);
    } finally {
      await removeLedger(mine.id);
    }
  });

  test('正在打字時邀請的卡片出現，不搶走游標', async ({ authedPage: page, testUser, hua, family }) => {
    let go = () => {};
    const gate = new Promise<void>((resolve) => { go = resolve; });
    await invite({ ledger: family, from: hua, to: testUser.email });
    await page.route('**/api/ledgers/invitations', async (route) => { await gate; await route.continue(); });
    await page.goto(`${PAGE}?invited=1`);
    await page.evaluate(() => { const field = Object.assign(document.createElement('input'), { id: 'typing' }); document.querySelector('main')!.append(field); field.focus(); });
    go();
    await expect(card(page, 'offer')).toBeVisible();
    await page.waitForTimeout(300);
    await expect(page.locator('#typing')).toBeFocused();
  });

  test('讀不到邀請的清單時，鈴鐺會說有些事情沒讀到', async ({ authedPage: page }) => {
    await page.route('**/api/ledgers/invitations', (route) => route.fulfill({ status: 503, json: {} }));
    await home(page);
    await bell(page).click();
    await expect(dialog(page)).toContainText('讀不到');
  });

  test('分頁在背景時不算看過「誰加入了」', async ({ authedPage: page, testUser, hua }) => {
    const ledger = await openLedger(testUser, '我們家');
    try {
      const { token } = await invite({ ledger, from: testUser, to: hua.email });
      await callAs(hua, 'POST', '/api/ledgers/invitations/accept', { token });
      await page.addInitScript(() => Object.defineProperty(document, 'visibilityState', { get: () => 'hidden' }));
      await home(page);
      await expect(card(page, 'joins')).toBeVisible();
      await page.waitForTimeout(3500);
      await home(page);
      await expect(card(page, 'joins')).toBeVisible();
    } finally {
      await removeLedger(ledger.id);
    }
  });

  test('打開邀請連結時，權杖不會跟著 Referer 送出去，也不留在瀏覽器裡', async ({ authedPage: page, testUser, hua, family }) => {
    const { token } = await invite({ ledger: family, from: hua, to: testUser.email }), leaked: string[] = [];
    page.on('request', (request) => { void request.allHeaders().then((headers) => { if (headers.referer?.includes(token)) leaked.push(request.url()); }).catch(() => {}); });
    await page.goto(`${PAGE}?invite=${token}`);
    await expect(card(page, 'offer')).toBeVisible();
    await page.waitForLoadState('networkidle');
    expect(leaked).toEqual([]);
    expect(await page.evaluate(() => JSON.stringify([{ ...localStorage }, { ...sessionStorage }, document.cookie]))).not.toContain(token);
  });
});
