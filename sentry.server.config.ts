// sentry.server.config.ts — Node.js 伺服器端 Sentry 初始化。
// 由 instrumentation.ts 的 register() 在 NEXT_RUNTIME=nodejs 時載入。
//
// 未設定 runtime SENTRY_DSN 時完全停用（部署者 opt-in）。
// 瀏覽器事件經 app/monitoring/route.ts 自製 tunnel 轉送，不轉送 IP 標頭。

import * as Sentry from '@sentry/nextjs';
import {
  SENTRY_DATA_COLLECTION,
  parseSentryTracesSampleRate,
  scrubSentryBreadcrumb,
  scrubSentryEvent,
  scrubSentrySpan,
} from './lib/sentryPrivacy';
import { getSentryDsn } from './lib/sentryRuntimeConfig';

const dsn = getSentryDsn();

Sentry.init({
  dsn,
  enabled: Boolean(dsn),
  environment: process.env.SENTRY_ENVIRONMENT || process.env.NODE_ENV,
  release:
    process.env.SENTRY_RELEASE ||
    process.env.NEXT_PUBLIC_SENTRY_RELEASE ||
    undefined,
  tracesSampleRate: parseSentryTracesSampleRate(
    process.env.SENTRY_TRACES_SAMPLE_RATE,
  ),
  dataCollection: SENTRY_DATA_COLLECTION,
  // 不擷取 console 輸出為麵包屑：啟動 log 會印一次性初始化憑證，
  // 不能隨後續錯誤事件送到 Sentry。
  integrations: (defaults) =>
    defaults.filter((integration) => integration.name !== 'Console'),
  beforeSend: scrubSentryEvent,
  beforeBreadcrumb: scrubSentryBreadcrumb,
  beforeSendSpan: scrubSentrySpan,
});
