// tests/lib/inAppBrowser.test.ts — 認出 LINE、Facebook 這些 App 自己的瀏覽器
import assert from 'node:assert/strict';
import test from 'node:test';
import { externalBrowserUrl, inAppBrowser } from '../../lib/inAppBrowser.ts';

const IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko)';
const ANDROID = 'Mozilla/5.0 (Linux; Android 14; Pixel 8 Build/AP1A) AppleWebKit/537.36 (KHTML, like Gecko)';

test('LINE 有參數可以換瀏覽器，其他 App 只能自己從選單打開', () => {
  assert.equal(inAppBrowser(`${IPHONE} Mobile/15E148 Safari Line/14.8.0`), 'line');
  assert.equal(inAppBrowser(`${ANDROID.replace('AP1A', 'AP1A; wv')} Version/4.0 Chrome/124.0 Mobile Safari/537.36 Line/14.8.0/IAB`), 'line');
  for (const agent of [
    `${IPHONE} Mobile/15E148 [FBAN/FBIOS;FBAV/470.0.0.32.107;FBBV/1]`,
    `${ANDROID} Version/4.0 Chrome/124.0 Mobile Safari/537.36 [FB_IAB/FB4A;FBAV/470.0.0.32;]`,
    `${IPHONE} Mobile/15E148 Instagram 330.0.0.40.92 (iPhone15,3; iOS 17_5)`,
    `${IPHONE} Mobile/15E148 Barcelona 320.0.0.1 (iPhone15,3)`,
    `${IPHONE} Mobile/15E148 MicroMessenger/8.0.49(0x1800312f)`,
    `${IPHONE} Mobile/15E148 musical_ly_2022803040 BytedanceWebview/d8a21c6`,
    `${ANDROID.replace('AP1A', 'AP1A; wv')} Version/4.0 Chrome/124.0 Mobile Safari/537.36`,
  ]) assert.equal(inAppBrowser(agent), 'other', agent);
});

test('一般的瀏覽器和加入主畫面都不提示', () => {
  for (const agent of [
    `${IPHONE} Version/17.5 Mobile/15E148 Safari/604.1`, `${IPHONE} CriOS/124.0 Mobile/15E148 Safari/604.1`,
    `${IPHONE} Mobile/15E148`, // 從主畫面打開
    `${ANDROID} Chrome/124.0 Mobile Safari/537.36`,
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36 Baseline/1',
  ]) assert.equal(inAppBrowser(agent), null, agent);
});

test('換瀏覽器打開的是同一頁，已經試過沒有用就不再給', () => {
  const page = 'https://asset.example/login?returnTo=%2Fsettings%2Fledgers%3Finvited%3D1';
  const url = new URL(externalBrowserUrl(page)!);
  assert.equal(url.searchParams.get('returnTo'), '/settings/ledgers?invited=1');
  assert.equal(url.searchParams.get('openExternalBrowser'), '1');
  assert.equal(externalBrowserUrl(url.href), null);
  // 網址裡的 returnTo 帶著這個參數不算，那是登入以後的事。
  assert.notEqual(externalBrowserUrl(`https://asset.example/login?returnTo=${encodeURIComponent('/settings/ledgers?invited=1&openExternalBrowser=1')}`), null);
});
