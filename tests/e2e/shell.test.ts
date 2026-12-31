// tests/e2e/shell.test.ts — 外框：側欄、頂欄、底部導覽、搜尋面板、待處理
import { randomUUID } from 'node:crypto';
import type { Locator, Page } from '@playwright/test';
import { assertNoSeriousA11yViolations } from './support/a11y';
import { query, setAdminRole } from './support/db';
import { test, expect } from './support/fixtures';
import { createE2ETransaction } from './support/testUser';
import { forceTheme } from './support/theme';

const PHONE = { width: 390, height: 844 };
const nav = (page: Page) => page.getByRole('navigation', { name: '主導覽列' });
const searchPanel = (page: Page) => page.getByRole('dialog', { name: '搜尋' });
/** 帳本清單讀回來，代表 React 已經接手，快捷鍵才有作用。 */
const ready = (page: Page) => expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(/.+/);

async function asViewer(page: Page, userId: string) {
  await page.route('**/api/ledgers', route => route.fulfill({ json: [
    { id: 'shared-viewer', name: '林家的共用帳本', isPersonal: false, isShared: true, role: 'viewer', timezone: 'Asia/Taipei' },
    { id: `personal:${userId}`, name: '', isPersonal: true, isShared: false, role: 'owner', timezone: 'Asia/Taipei' },
  ] }));
  await page.addInitScript(() => { if (!sessionStorage.getItem('viewer')) { sessionStorage.setItem('viewer', '1'); localStorage.setItem('assetpilot.active-ledger-id', 'shared-viewer'); } });
}

test('each section keeps its place in the navigation and its own tabs', async ({ authedPage: page }) => {
  for (const [path, section, tab] of [
    ['/stocks/transactions', '投資', '交易'], ['/finance/calendar', '交易', '行事曆'], ['/finance/goals', '規劃', '目標與貸款'],
    ['/finance/info-board', '分析', '年度月表'], ['/finance/tags', '設定', '標籤'], ['/settings/mcp-connections', '設定', 'AI 工具'],
  ]) {
    await page.goto(path);
    await expect(nav(page).locator('[aria-current]')).toHaveText([section]);
    await expect(page.getByRole('navigation', { name: `${section}的分頁` }).locator('[aria-current]')).toHaveText([tab]);
  }
});

test('tabs scroll the current one into view without moving the page', async ({ authedPage: page }) => {
  await page.setViewportSize({ width: 360, height: 780 });
  await page.goto('/settings/export');
  const current = page.getByRole('navigation', { name: '設定的分頁' }).locator('[aria-current]');
  await expect(current).toHaveText('匯入匯出');
  await expect(current).toBeInViewport({ ratio: 1 });
  expect(await page.evaluate(() => window.scrollY)).toBe(0);
});

test('the shell appears before any API answers', async ({ authedPage: page }) => {
  await page.route('**/api/**', () => {}); // 永遠不回應
  await page.goto('/finance/transactions');
  await expect(nav(page).getByRole('link')).toHaveCount(7);
  await expect(page.getByRole('navigation', { name: '交易的分頁' })).toBeVisible();
  await expect(page.getByRole('banner').getByRole('button', { name: '記一筆' })).toBeEnabled();
});

test('moving between pages never blanks the shell', async ({ authedPage: page }) => {
  await page.goto('/finance/transactions');
  await expect(page.locator('.shell-side .ledger-name')).toHaveText('個人帳本');
  await page.waitForLoadState('networkidle');
  // 之後每一支 API 都變慢，外框仍然要維持原樣。
  await page.route('**/api/**', async route => { await new Promise(resolve => setTimeout(resolve, 400)); await route.continue().catch(() => {}); });
  await page.evaluate(() => {
    const seen = new Set<string>();
    (window as unknown as { seen: Set<string> }).seen = seen;
    const watch = () => {
      const links = [...document.querySelectorAll<HTMLElement>('.side-link')].map(node => Math.round(node.getBoundingClientRect().top)).join();
      seen.add(`${document.querySelector('.shell-side .ledger-name')?.textContent}|${links}|${document.querySelector('.shell-side')?.clientWidth}`);
      requestAnimationFrame(watch);
    };
    watch();
  });
  for (const [name, path] of [['投資', '/stocks/portfolio'], ['設定', '/settings'], ['帳戶', '/finance/accounts']]) {
    await nav(page).getByRole('link', { name }).click();
    await expect(page).toHaveURL(new RegExp(`${path}$`));
    await expect(nav(page).locator('[aria-current="page"]')).toHaveText(name);
  }
  // 每一個畫面的帳本名稱、連結位置、側欄寬度都相同。
  expect(await page.evaluate(() => [...(window as unknown as { seen: Set<string> }).seen])).toHaveLength(1);
});

test('the shell stays while pages change, so nothing about it is asked again', async ({ authedPage: page }) => {
  await page.goto('/finance/transactions');
  await expect(page.locator('.shell-side .ledger-name')).toHaveText('個人帳本');
  await page.waitForLoadState('networkidle');
  await page.locator('.shell-side').evaluate(node => { (node as HTMLElement).dataset.same = 'yes'; });
  const asked: string[] = [];
  page.on('request', request => asked.push(new URL(request.url()).pathname));
  for (const [name, path] of [['投資', '/stocks/portfolio'], ['帳戶', '/finance/accounts'], ['規劃', '/finance/budget']]) {
    await nav(page).getByRole('link', { name }).click();
    await expect(page).toHaveURL(new RegExp(`${path}$`));
    await expect(page.locator('[data-page-head] h1')).toBeVisible();
  }
  await page.waitForLoadState('networkidle');
  await expect(page.locator('.shell-side')).toHaveAttribute('data-same', 'yes');
  expect(asked.filter(path => path === '/api/ledgers')).toHaveLength(0);
  expect(asked.filter(path => path === '/api/users/me')).toHaveLength(3); // 每次換頁確認一次登入的人
});

test('an open panel does not follow to the next page', async ({ authedPage: page }) => {
  await page.goto('/finance/budget');
  await page.goto('/finance/accounts');
  await ready(page);
  await page.keyboard.press('Control+k');
  await expect(page.getByRole('combobox', { name: '搜尋功能或交易' })).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL(/\/finance\/budget$/);
  await expect(page.getByRole('dialog')).toHaveCount(0);
});

test('keyboard focus stays on the link after the page changes', async ({ authedPage: page }) => {
  await page.goto('/dashboard');
  await ready(page);
  const link = nav(page).getByRole('link', { name: '規劃' });
  await link.focus();
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/budget$/);
  await expect(link).toBeFocused();
  await page.keyboard.press('Tab');
  await expect(nav(page).getByRole('link', { name: '分析' })).toBeFocused();
});

test('the search panel works with the keyboard alone', async ({ authedPage: page }, testInfo) => {
  await page.goto('/finance/accounts');
  const open = page.getByRole('banner').getByRole('button', { name: '搜尋功能或交易' });
  await ready(page);
  await open.focus();
  await page.keyboard.press('Control+k');
  const input = searchPanel(page).getByRole('combobox');
  await expect(input).toBeFocused();
  await assertNoSeriousA11yViolations(page, testInfo, 'search-panel');

  const active = async () => page.locator(`[id="${await input.getAttribute('aria-activedescendant')}"]`).innerText();
  expect(await active()).toContain('記一筆');
  await page.keyboard.press('ArrowDown');
  expect(await active()).toContain('隱藏金額');
  await page.keyboard.press('ArrowUp');
  await page.keyboard.press('ArrowUp'); // 從第一筆往上回到最後一筆
  expect(await active()).toContain('報表');
  await page.keyboard.press('Escape');
  await expect(searchPanel(page)).toBeHidden();
  await expect(open).toBeFocused();

  await page.keyboard.press('Control+k');
  await input.fill('載具');
  await expect(searchPanel(page).getByRole('status')).toHaveText('找到 1 個結果');
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/invoices$/);

  await page.keyboard.press('Control+k');
  await expect(searchPanel(page).getByRole('group', { name: '最近用過' }).getByRole('option')).toHaveCount(1);
  await input.fill('星巴克');
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(url => url.pathname === '/finance/transactions' && url.searchParams.get('keyword') === '星巴克');
});

test.describe('without the service worker', () => {
  test.use({ serviceWorkers: 'block' }); // 它會自己抓樣式檔，下面的拖慢就沒有作用

  test('typing while the rest of the page is still loading never loses a character', async ({ authedPage: page }) => {
    // 閒下來才載入的程式如果帶著樣式檔，React 會壓住所有更新等它載完，這時打的字會被改回去。
    await page.addInitScript(() => { window.requestIdleCallback = (callback) => window.setTimeout(callback as () => void, 1200); });
    await page.goto('/finance/accounts');
    await ready(page);
    await page.route('**/*.css', async (route) => { await new Promise((resolve) => setTimeout(resolve, 300)); await route.continue(); });
    await page.keyboard.press('Control+k');
    const input = searchPanel(page).getByRole('combobox'), text = 'abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz';
    await input.pressSequentially(text, { delay: 40 });
    await expect(input).toHaveValue(text);
  });

  test('what people choose, type and press before the program has loaded still counts', async ({ authedPage: page }) => {
    let release = () => {};
    const loaded = new Promise<void>((resolve) => { release = resolve; });
    await page.route('**/_next/static/**/*.js', async (route) => { await loaded; await route.continue(); });
    await page.goto('/settings/export', { waitUntil: 'commit' });
    await page.getByLabel('匯出格式').selectOption('xlsx');
    await page.getByRole('button', { name: '記一筆' }).first().click();
    release();
    await expect(page.getByRole('dialog').getByText('記一筆').first()).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(page.getByRole('button', { name: '匯出 Excel：交易記錄' })).toBeVisible();
    await expect(page.getByLabel('匯出格式')).toHaveValue('xlsx');
  });

  test('an email typed before the program has loaded is not wiped by the next change', async ({ page }) => {
    let release = () => {};
    const loaded = new Promise<void>((resolve) => { release = resolve; });
    await page.route('**/_next/static/**/*.js', async (route) => { await loaded; await route.continue(); });
    const sent: string[] = [];
    await page.route('**/api/auth/recovery/verify', async (route) => { sent.push(route.request().postDataJSON().email); await route.fulfill({ status: 401, json: { error: 'x' } }); });
    await page.goto('/login/recovery', { waitUntil: 'commit' });
    await page.getByRole('textbox').first().pressSequentially('someone@example.com');
    release();
    await page.waitForLoadState('networkidle'); // 程式接手以後按鈕才有作用
    await page.getByRole('textbox').last().fill('ABCD-EFGH-JKLM');
    await page.getByRole('button', { name: '驗證復原碼' }).click();
    await expect.poll(() => sent).toEqual(['someone@example.com']);
    await expect(page.getByRole('textbox').first()).toHaveValue('someone@example.com');
  });
});

test('the search shortcut works again right after closing, but never on top of another window', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  await ready(page);
  for (let round = 0; round < 5; round += 1) {
    await page.keyboard.press('Control+k');
    await expect(searchPanel(page).getByRole('combobox')).toBeFocused();
    // 收起的動畫還沒結束就再按一次。
    await page.evaluate(() => {
      const press = (key: string, ctrlKey = false) => (document.activeElement ?? document.body).dispatchEvent(new KeyboardEvent('keydown', { key, ctrlKey, bubbles: true, cancelable: true }));
      press('Escape');
      return new Promise<void>((resolve) => { setTimeout(() => { press('k', true); resolve(); }, 60); });
    });
    await expect(searchPanel(page).getByRole('combobox')).toBeFocused();
    await page.keyboard.press('Escape');
    await expect(searchPanel(page)).toBeHidden();
  }
  await page.getByRole('banner').getByRole('button', { name: '記一筆' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(1);
  await page.keyboard.press('Control+k');
  await expect(page.getByRole('dialog')).toHaveCount(1);
  await expect(searchPanel(page)).toHaveCount(0);
});

test('Enter while composing Chinese text belongs to the input method', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  await ready(page);
  await page.keyboard.press('Control+k');
  const input = searchPanel(page).getByRole('combobox');
  await expect(input).toBeFocused();
  const session = await page.context().newCDPSession(page);
  await session.send('Input.imeSetComposition', { text: 'ㄈㄚ', selectionStart: 2, selectionEnd: 2 });
  await expect(input).toHaveValue('ㄈㄚ');
  // 選字中的 Enter、方向鍵、Esc：瀏覽器送出的 keyCode 都是 229。
  for (const key of ['Enter', 'ArrowDown', 'Escape']) {
    await input.evaluate((node, pressed) => node.dispatchEvent(new KeyboardEvent('keydown', { key: pressed, keyCode: 229, isComposing: true, bubbles: true, cancelable: true })), key);
  }
  // Safari 在選字結束後才送出 Enter，isComposing 已經是 false。
  await input.evaluate(node => node.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', keyCode: 229, bubbles: true, cancelable: true })));
  await expect(searchPanel(page)).toBeVisible();
  await expect(page).toHaveURL(/\/finance\/accounts$/);
  await session.send('Input.insertText', { text: '發票' });
  await page.keyboard.press('Enter');
  await expect(page).toHaveURL(/\/finance\/invoices$/);
});

test('phone navigation converts the old four-item choice', async ({ authedPage: page, testUser }) => {
  await page.setViewportSize(PHONE);
  await page.addInitScript(id => localStorage.setItem(`assetpilot.primary-navigation.v1.${encodeURIComponent(id)}`, JSON.stringify(['home', 'reports', 'goals', 'stocks'])), testUser.id);
  await page.goto('/finance/goals');
  await expect(nav(page).getByRole('link')).toHaveText(['首頁', '分析', '目標', '更多']);
  await expect(nav(page).locator('[aria-current]')).toHaveText(['目標']);
});

test('the plus button always opens the record form and explains itself to viewers', async ({ authedPage: page, testUser }) => {
  await page.setViewportSize(PHONE);
  await page.goto('/finance/reports');
  await nav(page).getByRole('button', { name: '記一筆' }).click();
  await expect(page.getByRole('dialog', { name: '記一筆' })).toBeVisible();

  await asViewer(page, testUser.id);
  await page.goto('/finance/reports');
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveAccessibleDescription('唯讀');
  await nav(page).getByRole('button', { name: '記一筆' }).click();
  const note = page.getByRole('dialog', { name: '這本帳只能看' });
  await expect(note).toContainText('林家的共用帳本');
  await note.getByRole('button', { name: '換到個人帳本' }).click();
  await expect(page.getByRole('combobox', { name: '目前帳本' })).toHaveValue(`personal:${testUser.id}`);
});

test('version info lists what changed, newest first, and can be retried', async ({ authedPage: page }, testInfo) => {
  let ready = false;
  await page.route('**/api/changelog', (route) => ready ? route.fulfill({ json: {
    currentVersion: '7.0.0', localCurrentVersion: '7.0.0', latestVersion: '7.1.0', updateAvailable: true,
    releases: [
      { version: '7.1.0', date: '2026-12-25', title: '全新介面', changes: [...Array(7).keys()].map((n) => ({ tag: n ? 'improved' : 'warning', text: `第 ${n + 1} 項` })) },
      { version: '7.0.0', date: '2026-12-24', title: '伺服器改寫', changes: [{ tag: 'fixed', text: '修好日期' }] },
    ],
  } }) : route.fulfill({ status: 500, json: { error: 'x' } }));
  await page.goto('/more');
  await page.getByRole('button', { name: '版本資訊' }).click();
  const sheet = page.getByRole('dialog', { name: '版本資訊' });
  await expect(sheet.getByRole('alert')).toContainText('讀取版本資訊失敗');
  ready = true;
  await sheet.getByRole('button', { name: '再試一次' }).click();
  await expect(sheet.getByText('有新版本 v7.1.0 可更新')).toBeVisible();
  await expect(sheet.getByRole('heading', { level: 3 })).toHaveText(['新版本改了什麼', '你的版本已經有的']);
  await expect(sheet.getByRole('article').first().getByRole('listitem')).toHaveCount(4);
  await sheet.getByRole('button', { name: '看全部 7 項' }).click();
  await expect(sheet.getByRole('article').first().getByRole('listitem')).toHaveCount(7);
  await assertNoSeriousA11yViolations(page, testInfo, 'version-info');
  await page.keyboard.press('Escape');
  await expect(sheet).toBeHidden();
});

test('a maximized window is filled, and the tools stay at its right edge', async ({ authedPage: page, testUser }) => {
  test.setTimeout(180_000);
  await setAdminRole(testUser.id, 'super');
  for (const [width, gutter] of [[1440, 32], [1700, 32], [1920, 40], [2560, 40], [3440, 40]]) {
    await page.setViewportSize({ width, height: 1000 });
    for (const path of ['/dashboard', '/finance/transactions', '/finance/accounts', '/stocks/portfolio', '/finance/budget', '/finance/reports', '/finance/categories', '/finance/tags', '/settings/account', '/settings/export', '/settings/admin']) {
      await page.goto(path, { waitUntil: 'networkidle' }); // 讀取中的骨架本來就排滿，要等真正的內容
      // 右邊剩下的寬度：頂欄最右邊的按鈕、內容、最右邊的卡片。都等於固定的邊距，沒有多出來的空白。新帳號只有空白提示也一樣。
      await expect.poll(() => page.evaluate(() => {
        const room = document.documentElement.clientWidth;
        const right = (selector: string) => Math.min(...[...document.querySelectorAll(selector)].map(node => Math.round(room - node.getBoundingClientRect().right)));
        return { tools: right('.shell-add'), content: right('.shell-main > :last-child'), cards: right('.shell-main .rounded-card'), sideways: document.documentElement.scrollWidth > room };
      }), `${path} ${width}`).toEqual({ tools: gutter, content: gutter, cards: gutter, sideways: false });
    }
  }
});

test('home puts recent entries and spending side by side once there is room', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { type: 'expense', amount: 120, note: '午餐' });
  const top = (name: string) => page.getByRole('region', { name, exact: true }).evaluate(node => Math.round(node.getBoundingClientRect().top));
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto('/dashboard');
  await expect(page.locator('[data-home="ready"]')).toBeVisible();
  expect(await top('花在哪裡')).toBeGreaterThan(await top('最近交易'));
  await page.setViewportSize({ width: 1920, height: 1000 });
  await expect.poll(async () => await top('花在哪裡') - await top('最近交易')).toBe(0);
});

test('fixed bars never cover the end of the page or the offline notice', async ({ authedPage: page, context }) => {
  await page.setViewportSize(PHONE);
  await page.goto('/more');
  const dockTop = async () => (await nav(page).boundingBox())!.y;
  const last = page.getByRole('button', { name: '版本資訊' });
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await expect.poll(async () => { const box = (await last.boundingBox())!; return box.y + box.height; }).toBeLessThan(await dockTop());

  await context.setOffline(true);
  const notice = page.locator('.offline-sync-bar');
  await expect(notice).toBeVisible();
  const box = (await notice.boundingBox())!;
  expect(box.y + box.height).toBeLessThan(await dockTop());
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await expect.poll(async () => { const end = (await last.boundingBox())!; return end.y + end.height; }).toBeLessThan(box.y);
  await context.setOffline(false);
});

/** 瀏覽器說可以安裝。真的事件只有正式的瀏覽器才會給。 */
const offerInstall = (page: Page) => page.evaluate(() => {
  const event = Object.assign(new Event('beforeinstallprompt', { cancelable: true }), { prompt: async () => { document.documentElement.dataset.prompted = '1'; } });
  window.dispatchEvent(event);
});

test('the install hint waits a day, stays clear of the main number and can be refused for good', async ({ authedPage: page }, testInfo) => {
  const hint = page.locator('.shell-floats').getByText('裝到這台裝置後');
  await page.goto('/dashboard');
  await ready(page);
  await offerInstall(page);
  await expect(page.locator('.shell-side')).toBeVisible();
  await expect(hint).toHaveCount(0); // 第一天不打擾
  // 但「更多」裡找得到。
  await page.goto('/more');
  await ready(page);
  await offerInstall(page);
  await page.getByRole('button', { name: '裝到這台裝置' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-prompted', '1');
  await expect(page.getByRole('button', { name: '裝到這台裝置' })).toHaveCount(0);

  await page.evaluate(() => localStorage.setItem('assetpilot.firstSeen', String(Date.now() - 30 * 3600_000)));
  for (const [width, height, zoom] of [[1440, 900, 1], [390, 844, 1], [390, 844, 2]]) {
    await page.setViewportSize({ width, height });
    await page.goto('/dashboard');
    if (zoom > 1) await page.addStyleTag({ content: 'html { font-size: 200% !important; }' });
    await ready(page);
    await offerInstall(page);
    await expect(hint).toBeVisible();
    const card = (await page.locator('.shell-float').boundingBox())!, dock = await nav(page).boundingBox();
    expect(card.y, `${width}×${zoom} 不能蓋住上半部的主要數字`).toBeGreaterThan(height * (zoom > 1 ? 0.35 : 0.6));
    expect(card.y + card.height).toBeLessThanOrEqual(width < 600 ? dock!.y : height);
    expect(card.x).toBeGreaterThanOrEqual(0);
    expect(card.x + card.width).toBeLessThanOrEqual(width);
    expect((await hint.boundingBox())!.width).toBeGreaterThan(120); // 不會變成一字一行
    if (process.env.SHELL_SHOTS) await page.screenshot({ path: `${process.env.SHELL_SHOTS}/install-${width}-${zoom}.png` });
  }
  await assertNoSeriousA11yViolations(page, testInfo, 'install-hint');
  await page.getByRole('button', { name: '不用了' }).click();
  await expect(hint).toHaveCount(0);
  await page.reload();
  await ready(page);
  await offerInstall(page);
  await expect(hint).toHaveCount(0);
});

test('entries the server refused are listed with the reason, and deleting one asks first', async ({ authedPage: page, testUser }, testInfo) => {
  await page.setViewportSize(PHONE);
  await page.goto('/dashboard');
  await ready(page);
  const item = (id: string, note: string, amount: number, extra = {}) => ({
    id: id.repeat(32), kind: 'transaction', payload: { type: 'expense', amount, currency: 'TWD', date: '2026-12-20', categoryId: 'missing-category', note }, createdAt: Date.now(), attempts: 1, status: 'failed', lastError: '分類不存在', ...extra,
  });
  await page.evaluate(([name, value]) => localStorage.setItem(name, value), [`assetpilot.offlineQueue.${testUser.id}`, JSON.stringify([item('a', '離線的午餐', 120), item('b', '離線的車票', 45), item('c', '', 9, { payload: { type: 'expense', amount: 9, currency: 'TWD', date: '2026-12-21', note: '' } })])]);
  await page.reload();
  await ready(page);
  const card = page.locator('.shell-floats');
  await expect(card).toContainText('3 筆沒有送出去');
  await card.getByRole('button', { name: '看是哪幾筆' }).click();
  const sheet = page.getByRole('dialog', { name: '沒有送出去的帳' });
  const lunch = sheet.getByRole('listitem').filter({ hasText: '離線的午餐' });
  await expect(lunch).toContainText('−120');
  await expect(lunch).toContainText('2026/12/20');
  await expect(lunch).toContainText('分類不存在');
  if (process.env.SHELL_SHOTS) await page.screenshot({ path: `${process.env.SHELL_SHOTS}/unsent.png` });
  await assertNoSeriousA11yViolations(page, testInfo, 'unsent-sheet');

  await lunch.getByRole('button', { name: '刪除' }).click();
  const confirm = page.getByRole('dialog', { name: '刪除這一筆？' });
  await expect(confirm).toContainText('離線的午餐');
  await expect(confirm).toContainText('−120');
  await confirm.getByRole('button', { name: '取消' }).click();
  await expect(lunch).toBeVisible();
  await lunch.getByRole('button', { name: '刪除' }).click();
  await confirm.getByRole('button', { name: '刪除' }).click();
  await expect(lunch).toHaveCount(0);
  await expect(sheet.getByRole('listitem')).toHaveCount(2);

  // 沒有分類的那一筆送得出去；分類不存在的又被拒絕，留在清單裡。
  await sheet.getByRole('button', { name: '全部再試一次' }).click();
  await expect(sheet.getByRole('listitem')).toHaveCount(1);
  await expect(sheet).toContainText('離線的車票');
  const saved = await query<{ amount: string }>('SELECT amount::text AS amount FROM transactions WHERE user_id = $1', [testUser.id]);
  expect(saved.map((row) => Number(row.amount))).toEqual([9]);
});

test('the bell lists what needs attention and stays quiet otherwise', async ({ authedPage: page }, testInfo) => {
  await page.goto('/finance/accounts');
  await page.getByRole('button', { name: '待處理', exact: true }).click();
  const panel = page.getByRole('dialog', { name: '待處理' });
  await expect(panel.getByRole('status')).toHaveText('沒有要處理的事');
  await page.keyboard.press('Escape');

  await page.route('**/api/home', async route => {
    const home = await (await route.fetch()).json();
    await route.fulfill({ json: { ...home, todo: { ...home.todo, invoices: 3 } } });
  });
  await page.reload();
  await page.getByRole('button', { name: '待處理，3 件' }).click();
  await assertNoSeriousA11yViolations(page, testInfo, 'todo-panel');
  await panel.getByRole('link', { name: /3 張發票待確認/ }).click();
  await expect(page).toHaveURL(/\/finance\/invoices$/);

  await page.route('**/api/home', route => route.fulfill({ status: 500, json: {} }));
  await page.goto('/finance/accounts');
  await page.getByRole('button', { name: /^待處理/ }).click();
  await expect(panel.getByRole('alert')).toContainText('讀不到');
});

/** 這個元素（或它裡面）有沒有 2px 以上、系統選取色的框或底線。 */
const highlighted = (item: Locator) => item.evaluate(node => {
  const probe = node.ownerDocument.body.appendChild(document.createElement('i'));
  probe.style.color = 'Highlight';
  const color = getComputedStyle(probe).color;
  probe.remove();
  return [node, ...node.querySelectorAll('*')].some(part => [undefined, '::after'].some(pseudo => {
    const style = getComputedStyle(part, pseudo);
    if (pseudo && style.content === 'none') return false;
    return (style.borderTopColor === color && parseFloat(style.borderTopWidth) >= 2 && style.borderTopStyle !== 'none')
      || (style.backgroundColor === color && parseFloat(style.height) >= 2);
  }));
});

test('high contrast mode still shows which one is selected', async ({ authedPage: page, testUser }) => {
  await createE2ETransaction(testUser.id, { amount: 120, date: '2026-02-10' });
  await query('INSERT INTO transaction_tags (id, user_id, name, name_key, color, created_at, updated_at) VALUES ($1, $2, $3, $3, $4, 1, 1)', [randomUUID(), testUser.id, '出差', '#3b82f6']);
  await page.emulateMedia({ forcedColors: 'active', colorScheme: 'dark' });
  const pick = async (on: Locator, off: Locator) => {
    await expect.poll(() => highlighted(on)).toBe(true);
    expect(await highlighted(off)).toBe(false);
  };

  await page.goto('/finance/transactions');
  await pick(nav(page).getByRole('link', { name: '交易' }), nav(page).getByRole('link', { name: '帳戶' }));
  const tabs = page.getByRole('navigation', { name: '交易的分頁' });
  await pick(tabs.getByRole('link', { name: '明細' }), tabs.getByRole('link', { name: '行事曆' }));
  await page.getByRole('button', { name: '外觀與帳號' }).click();
  await pick(page.locator('.theme-switch label:has(:checked)'), page.locator('.theme-switch label:not(:has(:checked))').first());
  await page.keyboard.press('Escape');

  await page.getByRole('button', { name: '更多篩選' }).click();
  const chip = page.getByRole('button', { name: '出差' }), only = page.getByRole('switch', { name: '只看計入統計的' });
  expect(await highlighted(chip)).toBe(false);
  await chip.click();
  await expect.poll(() => highlighted(chip)).toBe(true);
  await only.uncheck();
  await expect.poll(() => highlighted(only)).toBe(false);
  await only.check();
  await expect.poll(() => highlighted(only)).toBe(true);

  await page.goto('/dashboard?month=2026-02');
  const kind = page.getByRole('radiogroup', { name: '看支出或收入' }).locator('label');
  await pick(kind.filter({ hasText: '支出' }), kind.filter({ hasText: '收入' }));
  await page.setViewportSize(PHONE);
  await pick(nav(page).getByRole('link', { name: '首頁' }), nav(page).getByRole('link', { name: '交易' }));
});

test('hiding amounts and the theme are one press away', async ({ authedPage: page }) => {
  await page.goto('/finance/accounts');
  const hide = page.getByRole('banner').getByRole('button', { name: '隱藏金額' });
  await hide.click();
  await expect(hide).toHaveAttribute('aria-pressed', 'true');
  await nav(page).getByRole('link', { name: '交易' }).click();
  await expect(page).toHaveURL(/\/finance\/transactions/);
  await expect(hide).toHaveAttribute('aria-pressed', 'true');

  await page.getByRole('button', { name: '外觀與帳號' }).click();
  await page.getByRole('radio', { name: '深色' }).check();
  await expect(page.locator('html')).toHaveClass(/dark-mode/);
});

for (const theme of ['light', 'dark'] as const) {
  for (const [label, size] of [['phone', PHONE], ['tablet', { width: 834, height: 1112 }], ['desktop', { width: 1440, height: 900 }]] as const) {
    test(`all features page has no serious violations (${label}, ${theme})`, async ({ authedPage: page }, testInfo) => {
      await page.setViewportSize(size);
      await forceTheme(page, theme);
      await page.goto('/more');
      await expect(page.getByRole('heading', { name: '更多', level: 1 })).toHaveCount(1);
      await expect(page.locator('h1')).toHaveCount(1);
      await assertNoSeriousA11yViolations(page, testInfo, `more-${label}-${theme}`);
    });
  }
}
