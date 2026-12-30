// lib/inAppBrowser.ts — 認出 LINE、Facebook 這些 App 自己的瀏覽器
//
// Google 不讓人在 App 內嵌的網頁裡登入，Passkey 在裡面也常常不能用，所以登入頁要先說明，並給一條走得通的路。

/** line 有參數可以改用手機的瀏覽器打開；other 只能請使用者自己從選單打開。 */
export type InAppBrowser = 'line' | 'other';

// 只列確定的。iPhone 上認不得的內嵌網頁和「加入主畫面」長得一樣，猜錯會嚇到從主畫面打開的人。
const OTHERS = /\bFB(?:AN|AV|_IAB)\b|\bInstagram\b|\bBarcelona\b|\bMicroMessenger\b|\bTwitter for\b|BytedanceWebview|musical_ly|\bTikTok\b|; wv\)/;

export function inAppBrowser(agent: string): InAppBrowser | null {
  if (/\bLine\/\d/.test(agent)) return 'line';
  return OTHERS.test(agent) ? 'other' : null;
}

const EXTERNAL = 'openExternalBrowser';

/** LINE 看到這個參數會改用手機的瀏覽器打開同一頁。已經帶過、卻還在 LINE 裡的話沒有用，回傳 null。 */
export function externalBrowserUrl(href: string): string | null {
  const url = new URL(href);
  if (url.searchParams.has(EXTERNAL)) return null;
  url.searchParams.set(EXTERNAL, '1');
  return url.href;
}
