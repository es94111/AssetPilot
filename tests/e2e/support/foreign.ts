// tests/e2e/support/foreign.ts — 從別的網站進來（網頁信箱、Apple 的登入頁）
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import type { Page } from '@playwright/test';

/**
 * 伺服器真正送出的登入 Cookie 是 SameSite=Strict。fixtures 的 authedPage 沒有設，
 * 從別的網站點連結進來時照樣會帶上，看不出問題。
 */
export const strictLogin = (page: Page, baseURL: string, token: string) => page.context().addCookies([
  { name: 'authToken', value: token, url: baseURL, httpOnly: true, secure: true, sameSite: 'Strict' },
]);

/** 打開網頁信箱，點信裡的連結。 */
export async function clickFromWebmail(page: Page, href: string) {
  await page.route('https://mail.example/', (route) => route.fulfill({ contentType: 'text/html; charset=utf-8', body: `<a href="${href}">接受帳本邀請</a>` }));
  await page.goto('https://mail.example/');
  await page.getByRole('link', { name: '接受帳本邀請' }).click();
}

/**
 * Apple 登入完成：Apple 的網頁把結果 POST 回來，伺服器存好登入再轉到 returnTo。
 * 回應的標頭和 server/internal/oauthlogin/apple.go 的 appleRedirect 相同，只有 Apple 的驗證由測試代替。
 */
export async function returnFromApple(page: Page, baseURL: string, token: string, returnTo: string) {
  const callback = http.createServer((_request, response) => response.writeHead(303, {
    Location: baseURL + returnTo, 'Cache-Control': 'no-store', 'Set-Cookie': `authToken=${token}; Path=/; Max-Age=604800; HttpOnly; Secure; SameSite=Strict`,
  }).end());
  await new Promise<void>((done) => callback.listen(0, done));
  try {
    // Cookie 不分連接埠，回呼要和網站同一個主機名稱。
    const action = Object.assign(new URL('/api/auth/apple/callback', baseURL), { port: String((callback.address() as AddressInfo).port) });
    await page.route('https://appleid.apple.com/', (route) => route.fulfill({ contentType: 'text/html; charset=utf-8', body: `<form method="post" action="${action}"><button>繼續</button></form>` }));
    await page.goto('https://appleid.apple.com/');
    await page.getByRole('button', { name: '繼續' }).click();
    await page.waitForURL((url) => url.origin === baseURL);
  } finally {
    callback.close();
  }
}
