// lib/sentryClientCapture.ts — 瀏覽器端錯誤上報（含啟動期緩衝）。
//
// 瀏覽器 Sentry 依部署者 runtime 設定非同步初始化（見
// instrumentation-client.ts）；初始化完成前的錯誤先緩衝、初始化後重播。
// 部署者未啟用時整批丟棄。這裡不匯入 SDK，錯誤邊界才不會把它帶進每一頁。

let send: ((error: unknown) => void) | null = null;
let disabled = false;
const bufferedErrors: unknown[] = [];
const MAX_BUFFERED_ERRORS = 20;

export function captureClientException(error: unknown): void {
  if (send) send(error);
  else if (!disabled && bufferedErrors.length < MAX_BUFFERED_ERRORS) bufferedErrors.push(error);
}

export function markSentryClientReady(capture: (error: unknown) => void): void {
  send = capture;
  for (const error of bufferedErrors.splice(0)) capture(error);
}

export function markSentryClientDisabled(): void {
  disabled = true;
  bufferedErrors.length = 0;
}
