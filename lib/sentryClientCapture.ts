// lib/sentryClientCapture.ts — 瀏覽器端錯誤上報（含啟動期緩衝）。
//
// 瀏覽器 Sentry 依部署者 runtime 設定非同步初始化（見
// instrumentation-client.ts）；初始化完成前錯誤邊界呼叫 captureException
// 會被 SDK 丟棄，因此先緩衝、初始化後重播。部署者未啟用時整批丟棄。

import * as Sentry from '@sentry/nextjs';

type SentryClientState = 'pending' | 'ready' | 'disabled';

let state: SentryClientState = 'pending';
const bufferedErrors: unknown[] = [];
const MAX_BUFFERED_ERRORS = 20;

export function captureClientException(error: unknown): void {
  if (state === 'ready') {
    Sentry.captureException(error);
  } else if (state === 'pending' && bufferedErrors.length < MAX_BUFFERED_ERRORS) {
    bufferedErrors.push(error);
  }
}

export function markSentryClientReady(): void {
  state = 'ready';
  for (const error of bufferedErrors.splice(0)) {
    Sentry.captureException(error);
  }
}

export function markSentryClientDisabled(): void {
  state = 'disabled';
  bufferedErrors.length = 0;
}
