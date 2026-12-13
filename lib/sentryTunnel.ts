// lib/sentryTunnel.ts — 瀏覽器 Sentry 事件的同源 tunnel 轉送。
//
// 不使用 SDK 內建 serveTunnelIntegration：它會把 X-Forwarded-For 等
// client IP 標頭轉送給 Sentry，違反本專案不收集身分／IP 的設計。
// 這裡只轉送 envelope payload 與必要的 client hints（user-agent 等），
// 不轉送任何 IP 標頭、Cookie 或 Authorization；envelope 的 DSN 必須與
// 部署者設定的 SENTRY_DSN 完全一致，否則拒絕，避免被當開放代理。

/** envelope 大小上限（與 Sentry SDK tunnel handler 一致）。 */
export const SENTRY_TUNNEL_MAX_BYTES = 20 * 1024 * 1024;

/** 允許轉送的 client hints；刻意不含任何 IP 標頭。 */
const FORWARDED_CLIENT_HEADERS = [
  'user-agent',
  'sec-ch-ua',
  'sec-ch-ua-model',
  'sec-ch-ua-platform',
  'sec-ch-ua-platform-version',
  'origin',
] as const;

export function buildSentryTunnelForwardHeaders(
  requestHeaders: Headers,
): Record<string, string> {
  const headers: Record<string, string> = {
    'Content-Type': 'application/x-sentry-envelope',
  };
  for (const name of FORWARDED_CLIENT_HEADERS) {
    const value = requestHeaders.get(name);
    if (value) headers[name] = value;
  }
  return headers;
}

/** 從 envelope 第一行（JSON header）取出 DSN；格式不符回傳 null。 */
export function parseSentryEnvelopeDsn(body: Uint8Array): string | null {
  const newline = body.indexOf(10);
  const headerLine = newline === -1 ? body : body.subarray(0, newline);
  if (headerLine.length === 0 || headerLine.length > 65536) return null;
  try {
    const header = JSON.parse(new TextDecoder().decode(headerLine)) as {
      dsn?: unknown;
    };
    return typeof header.dsn === 'string' ? header.dsn : null;
  } catch {
    return null;
  }
}

/** 由部署者 DSN 推導 ingest envelope URL；DSN 格式不符回傳 null。 */
export function buildSentryIngestUrl(dsn: string): string | null {
  let url: URL;
  try {
    url = new URL(dsn);
  } catch {
    return null;
  }
  // DSN 路徑可含部署前綴（如 https://host/sentry/456），
  // 最後一段為 project ID，前綴保留在 ingest 路徑中。
  const segments = url.pathname.split('/').filter(Boolean);
  const projectId = segments.pop();
  if (!url.username || !projectId || !/^\d+$/.test(projectId)) return null;
  const prefix = segments.length > 0 ? `/${segments.join('/')}` : '';
  const ingest = new URL(
    `${url.protocol}//${url.host}${prefix}/api/${projectId}/envelope/`,
  );
  ingest.searchParams.set('sentry_key', url.username);
  ingest.searchParams.set('sentry_version', '7');
  ingest.searchParams.set('sentry_client', 'assetpilot-tunnel');
  return ingest.toString();
}
