// lib/sentryClient.ts — 瀏覽器端的 Sentry。只有部署者啟用時才由 instrumentation-client.ts 載入。
//
// 只從 SDK 取用到的三個函式，打包時才不會帶進整個套件。
import { captureException, captureRouterTransitionStart, init } from '@sentry/nextjs';
import { SENTRY_DATA_COLLECTION, scrubSentryBreadcrumb, scrubSentryEvent, scrubSentrySpan } from './sentryPrivacy';

export interface SentryBrowserConfig {
  dsn: string;
  environment: string;
  tracesSampleRate: number;
}

/** 開始回報，回傳上報錯誤與換頁的函式。 */
export function startSentry(config: SentryBrowserConfig) {
  init({
    dsn: config.dsn,
    environment: config.environment,
    release: process.env.NEXT_PUBLIC_SENTRY_RELEASE || undefined,
    tracesSampleRate: config.tracesSampleRate,
    // 財務 App：不錄製畫面回溯，也不收集身分／Cookie／標頭／內文／query。
    replaysSessionSampleRate: 0,
    replaysOnErrorSampleRate: 0,
    dataCollection: SENTRY_DATA_COLLECTION,
    // 不擷取 console 輸出為麵包屑（log 可能含機敏內容）。
    integrations: (defaults) => defaults.filter((integration) => integration.name !== 'Console'),
    tunnel: '/monitoring',
    beforeSend: scrubSentryEvent,
    beforeBreadcrumb: scrubSentryBreadcrumb,
    beforeSendSpan: scrubSentrySpan,
  });
  return { captureException, captureRouterTransitionStart };
}
