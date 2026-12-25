// instrumentation-client.ts — 瀏覽器端 Sentry 初始化（Next.js 16 慣例檔名）。
//
// 啟用開關是部署者的 runtime 設定：先向 /api/sentry-config 取得 DSN，
// 未設定（dsn 為 null）時不初始化 SDK。公開映像不內嵌 DSN 啟用狀態，
// 自托管者不會把診斷資料送到發行者的 Sentry 專案。
// 事件經同源 /monitoring tunnel 轉送（CSP connect-src 維持 'self'，
// 伺服器不轉送 IP／Cookie 標頭）。不啟用 Session Replay；
// 隱私遮蔽見 lib/sentryPrivacy.ts。
//
// SDK 不小（壓縮後約 80 KB），啟用時才下載，沒有啟用的網站不必負擔，畫面也不用等它。

import { captureClientException, markSentryClientDisabled, markSentryClientReady } from './lib/sentryClientCapture';

// runtime 設定載入前先緩衝全域錯誤，初始化後重播（未啟用則丟棄）。
function onWindowError(event: ErrorEvent): void {
  captureClientException(event.error ?? event.message);
}
function onUnhandledRejection(event: PromiseRejectionEvent): void {
  captureClientException(event.reason);
}
window.addEventListener('error', onWindowError);
window.addEventListener('unhandledrejection', onUnhandledRejection);

let transition: ((href: string, navigationType: string) => void) | null = null;

async function initSentryFromRuntimeConfig(): Promise<void> {
  try {
    const response = await fetch('/api/sentry-config', { credentials: 'same-origin', cache: 'no-store' });
    const config = response.ok ? await response.json() : null;
    if (!config?.dsn) {
      markSentryClientDisabled();
      return;
    }
    const { startSentry } = await import('./lib/sentryClient');
    const sentry = startSentry(config);
    transition = sentry.captureRouterTransitionStart;
    markSentryClientReady(sentry.captureException);
  } catch {
    markSentryClientDisabled(); // 讀不到設定，或下載不到 SDK
  } finally {
    // 啟用之後由 SDK 自己接手全域錯誤。
    window.removeEventListener('error', onWindowError);
    window.removeEventListener('unhandledrejection', onUnhandledRejection);
  }
}

void initSentryFromRuntimeConfig();

export const onRouterTransitionStart = (href: string, navigationType: string) => transition?.(href, navigationType);
