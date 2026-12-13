// sentry.edge.config.ts — Edge runtime（proxy.ts）Sentry 初始化。
// 由 instrumentation.ts 的 register() 在 NEXT_RUNTIME=edge 時載入。
// 未設定 DSN 時完全停用；隱私遮蔽見 lib/sentryPrivacy.ts。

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
  // 不擷取 console 輸出為麵包屑（log 可能含機敏內容）。
  integrations: (defaults) =>
    defaults.filter((integration) => integration.name !== 'Console'),
  beforeSend: scrubSentryEvent,
  beforeBreadcrumb: scrubSentryBreadcrumb,
  beforeSendSpan: scrubSentrySpan,
});
