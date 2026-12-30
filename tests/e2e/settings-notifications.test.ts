// tests/e2e/settings-notifications.test.ts — 通知設定：推播的開關與狀態、測試通知、定期寄送報表
//
// 無畫面的 Chromium 沒有推播服務，所以瀏覽器的部分用假的，伺服器收到的請求照真的檢查。
import type { Page } from '@playwright/test';
import { test, expect } from './support/fixtures';

test.use({ serviceWorkers: 'allow' }); // 瀏覽器推播要靠它

const KEY = 'BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM';

/** 假的瀏覽器推播。permission 是現在的權限，answer 是按下允許視窗的結果。 */
async function fakeBrowser(page: Page, permission: string, answer = 'granted') {
  await page.addInitScript(({ permission: first, answer: next }) => {
    let current = first;
    let subscription: unknown = null;
    Object.defineProperty(Notification, 'permission', { get: () => (window as any).allowed ?? current });
    Notification.requestPermission = async () => { current = next; return next as NotificationPermission; };
    PushManager.prototype.getSubscription = async () => subscription as PushSubscription | null;
    PushManager.prototype.subscribe = async () => {
      const endpoint = 'https://fcm.googleapis.com/fcm/send/e2e';
      subscription = { endpoint, toJSON: () => ({ endpoint, keys: { p256dh: 'p', auth: 'a' } }), unsubscribe: async () => { subscription = null; return true; } };
      return subscription as PushSubscription;
    };
  }, { permission, answer });
}

/** 假的伺服器推播：記住裝置，順便記下收到的請求。 */
async function fakeServer(page: Page) {
  const calls: string[] = [];
  let devices: unknown[] = [];
  await page.route('**/api/push/public-key', (route) => route.fulfill({ json: { enabled: true, publicKey: KEY } }));
  await page.route('**/api/push/subscriptions**', async (route) => {
    const request = route.request();
    if (request.method() === 'GET') return route.fulfill({ json: { subscriptions: devices.map((device) => ({ ...(device as object), isCurrent: Boolean(request.headers()['x-push-endpoint']) })) } });
    calls.push(request.method());
    devices = request.method() === 'POST' ? [{ id: 'd1', endpointHost: 'fcm.googleapis.com', userAgent: 'Mozilla/5.0 (Windows NT 10.0) Chrome/130.0 Safari/537.36', createdAt: Date.now(), lastSuccessAt: null, failureCount: 0, disabled: false }] : [];
    return route.fulfill({ json: { ok: true } });
  });
  await page.route('**/api/push/unsubscribe', (route) => { calls.push('unsubscribe'); devices = []; return route.fulfill({ json: { removed: 1 } }); });
  return calls;
}

const status = (page: Page) => page.locator('[data-push]');

test('打開、傳測試、關掉，狀態跟著變', async ({ authedPage: page }) => {
  await fakeBrowser(page, 'default');
  const calls = await fakeServer(page);
  await page.route('**/api/push/test', (route) => route.fulfill({ json: { ok: true, delivered: 1 } }));
  await page.goto('/settings/notifications');
  await expect(status(page)).toHaveAttribute('data-push', 'off');
  await page.getByRole('button', { name: '打開通知' }).click();
  await expect(status(page)).toHaveAttribute('data-push', 'on');
  const devices = page.getByRole('region', { name: '收通知的裝置' });
  await expect(devices.getByText('Windows · Chrome')).toBeVisible();
  await expect(devices.getByText('這台裝置', { exact: true })).toBeVisible();
  await page.getByRole('button', { name: '傳送測試通知' }).click();
  await expect(page.getByText('測試通知送到 1 台裝置了', { exact: false })).toBeVisible();

  // 從清單拿掉前先說會怎樣。
  await devices.getByRole('button', { name: /^拿掉/ }).click();
  await expect(page.getByRole('dialog')).toContainText('不會再收到推播通知');
  await page.getByRole('dialog').getByRole('button', { name: '先不要' }).click();

  await page.getByRole('button', { name: '關掉這台裝置的通知' }).click();
  await expect(status(page)).toHaveAttribute('data-push', 'off');
  expect(calls).toEqual(['POST', 'unsubscribe']);
});

test('瀏覽器拒絕過時說明怎麼打開，改好了可以接著打開', async ({ authedPage: page }) => {
  await fakeBrowser(page, 'denied', 'denied');
  await fakeServer(page);
  await page.goto('/settings/notifications');
  await expect(status(page)).toHaveAttribute('data-push', 'blocked');
  await expect(status(page).getByRole('listitem')).toHaveCount(3);
  await page.getByRole('button', { name: '改好了，再試一次' }).click();
  await expect(status(page).getByRole('alert')).toContainText('還是擋住的');
  await page.evaluate(() => { (window as any).allowed = 'granted'; });
  await page.getByRole('button', { name: '改好了，再試一次' }).click();
  await expect(status(page)).toHaveAttribute('data-push', 'on');
});

test('送不出測試通知時說原因，沒有網路時不假裝成功', async ({ authedPage: page }) => {
  await fakeBrowser(page, 'default');
  await fakeServer(page);
  await page.route('**/api/push/test', (route) => route.fulfill({ status: 409, json: { error: '尚未訂閱任何裝置', code: 'NoSubscription' } }));
  await page.goto('/settings/notifications');
  await page.getByRole('button', { name: '打開通知' }).click();
  await page.getByRole('button', { name: '傳送測試通知' }).click();
  await expect(page.getByRole('alert').filter({ hasText: '沒有收得到通知的裝置' })).toBeVisible();
  await page.unroute('**/api/push/test');
  await page.context().setOffline(true);
  await page.getByRole('button', { name: '傳送測試通知' }).click();
  await expect(page.getByRole('alert').filter({ hasText: '沒有網路' })).toBeVisible();
});

test('通知的種類和定期寄送報表真的存進伺服器', async ({ authedPage: page }) => {
  await page.route('**/api/push/public-key', (route) => route.fulfill({ json: { enabled: true, publicKey: KEY } }));
  await page.goto('/settings/notifications');
  const budget = page.getByRole('switch', { name: '預算超標' });
  await expect(budget).toBeChecked();
  await budget.click();
  await expect(page.getByText('「預算超標」不再通知')).toBeVisible();
  const shared = page.getByRole('switch', { name: '共用帳本' });
  await expect(shared).toBeChecked();
  await expect(shared).toHaveAccessibleDescription('有人邀請你，或有人加入你的共用帳本時');
  await shared.click();
  await expect(page.getByText('「共用帳本」不再通知')).toBeVisible();

  await page.getByRole('button', { name: '新增寄送' }).click();
  const sheet = page.getByRole('dialog');
  await sheet.getByText('每週', { exact: true }).click();
  await sheet.getByLabel('星期幾').selectOption({ label: '週日' });
  await sheet.getByLabel('幾點').fill('21:30');
  await sheet.getByRole('button', { name: '存好' }).click();
  await expect(sheet).toHaveCount(0);
  const mail = page.getByRole('switch', { name: '每週日 21:30' });
  await expect(mail).toBeChecked();
  await mail.click();
  await expect(page.getByText('已關掉定期寄送')).toBeVisible();

  await page.reload();
  await expect(page.getByRole('switch', { name: '預算超標' })).not.toBeChecked();
  await expect(page.getByRole('switch', { name: '共用帳本' })).not.toBeChecked();
  await expect(page.getByRole('switch', { name: '帳單到期' })).toBeChecked();
  await expect(mail).not.toBeChecked();
  await mail.click();
  await expect(page.getByText('已打開定期寄送')).toBeVisible();

  await page.getByRole('button', { name: '改「每週日 21:30」' }).click();
  await page.getByRole('dialog').getByRole('button', { name: '刪除' }).click();
  await page.getByRole('dialog').filter({ hasText: '刪除這個定期寄送？' }).getByRole('button', { name: '刪除', exact: true }).click();
  await expect(page.getByText('還沒有定期寄送')).toBeVisible();
});
