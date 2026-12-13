// instrumentation-client.ts — 瀏覽器端 Sentry 初始化（Next.js 16 慣例檔名）。
//
// 啟用開關是部署者的 runtime 設定：先向 /api/sentry-config 取得 DSN，
// 未設定（dsn 為 null）時不初始化 SDK。公開映像不內嵌 DSN 啟用狀態，
// 自托管者不會把診斷資料送到發行者的 Sentry 專案。
// 事件經同源 /monitoring tunnel 轉送（CSP connect-src 維持 'self'，
// 伺服器不轉送 IP／Cookie 標頭）。不啟用 Session Replay；
// 隱私遮蔽見 lib/sentryPrivacy.ts。

import * as Sentry from '@sentry/nextjs';
import {
  SENTRY_DATA_COLLECTION,
  scrubSentryBreadcrumb,
  scrubSentryEvent,
  scrubSentrySpan,
} from './lib/sentryPrivacy';
import {
  captureClientException,
  markSentryClientDisabled,
  markSentryClientReady,
} from './lib/sentryClientCapture';

interface SentryBrowserConfig {
  dsn: string | null;
  environment: string;
  tracesSampleRate: number;
}

// runtime 設定載入前先緩衝全域錯誤，初始化後重播（未啟用則丟棄）。
function onWindowError(event: ErrorEvent): void {
  captureClientException(event.error ?? event.message);
}
function onUnhandledRejection(event: PromiseRejectionEvent): void {
  captureClientException(event.reason);
}
window.addEventListener('error', onWindowError);
window.addEventListener('unhandledrejection', onUnhandledRejection);

function stopBufferingStartupErrors(): void {
  window.removeEventListener('error', onWindowError);
  window.removeEventListener('unhandledrejection', onUnhandledRejection);
}

async function initSentryFromRuntimeConfig(): Promise<void> {
  let config: SentryBrowserConfig;
  try {
    const response = await fetch('/api/sentry-config', {
      credentials: 'same-origin',
      cache: 'no-store',
    });
    if (!response.ok) {
      stopBufferingStartupErrors();
      markSentryClientDisabled();
      return;
    }
    config = (await response.json()) as SentryBrowserConfig;
  } catch {
    stopBufferingStartupErrors();
    markSentryClientDisabled();
    return;
  }
  if (!config.dsn) {
    stopBufferingStartupErrors();
    markSentryClientDisabled();
    return;
  }

  Sentry.init({
    dsn: config.dsn,
    environment: config.environment,
    release: process.env.NEXT_PUBLIC_SENTRY_RELEASE || undefined,
    tracesSampleRate: config.tracesSampleRate,
    // 財務 App：不錄製畫面回溯，也不收集身分／Cookie／標頭／內文／query。
    replaysSessionSampleRate: 0,
    replaysOnErrorSampleRate: 0,
    dataCollection: SENTRY_DATA_COLLECTION,
    // 不擷取 console 輸出為麵包屑（log 可能含機敏內容）。
    integrations: (defaults) =>
      defaults.filter((integration) => integration.name !== 'Console'),
    tunnel: '/monitoring',
    beforeSend: scrubSentryEvent,
    beforeBreadcrumb: scrubSentryBreadcrumb,
    beforeSendSpan: scrubSentrySpan,
  });
  stopBufferingStartupErrors();
  markSentryClientReady();
}

void initSentryFromRuntimeConfig();

export const onRouterTransitionStart = Sentry.captureRouterTransitionStart;
