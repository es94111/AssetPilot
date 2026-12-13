// lib/sentryRuntimeConfig.ts — Sentry runtime 設定（伺服器端讀取）。
//
// 啟用開關是部署者設定的 runtime 環境變數 SENTRY_DSN：公開映像不內嵌
// DSN 啟用狀態，自托管者未設定 SENTRY_DSN 時，伺服器端與瀏覽器端都不
// 會送出任何診斷資料。瀏覽器端經 /api/sentry-config 取得這份設定後才
// 初始化 SDK（見 instrumentation-client.ts）。

import { parseSentryTracesSampleRate } from './sentryPrivacy';

export interface SentryBrowserConfig {
  dsn: string | null;
  environment: string;
  tracesSampleRate: number;
}

/**
 * 部署者 opt-in 的 DSN；未設定回傳 undefined（完全停用）。
 * 正規化為公開形式（移除舊式 DSN 的 password 段），讓瀏覽器 envelope
 * 的 DSN 與 tunnel allowlist 比對一致，也不把 secret 段送到瀏覽器。
 */
export function getSentryDsn(): string | undefined {
  const dsn = process.env.SENTRY_DSN?.trim();
  if (!dsn) return undefined;
  try {
    const url = new URL(dsn);
    url.password = '';
    return url.toString();
  } catch {
    return dsn;
  }
}

export function getSentryBrowserConfig(): SentryBrowserConfig {
  return {
    dsn: getSentryDsn() ?? null,
    environment: process.env.SENTRY_ENVIRONMENT || process.env.NODE_ENV || 'production',
    tracesSampleRate: parseSentryTracesSampleRate(
      process.env.SENTRY_TRACES_SAMPLE_RATE,
    ),
  };
}
