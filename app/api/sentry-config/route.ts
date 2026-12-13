// app/api/sentry-config/route.ts — 瀏覽器端 Sentry runtime 設定。
// DSN 由部署者以 SENTRY_DSN 環境變數 opt-in；未設定時 dsn 為 null，
// 瀏覽器 SDK 不初始化。公開映像不內嵌啟用狀態。

import { NextResponse } from 'next/server';
import { getSentryBrowserConfig } from '@/lib/sentryRuntimeConfig';

export const dynamic = 'force-dynamic';

export async function GET() {
  return NextResponse.json(getSentryBrowserConfig(), {
    headers: { 'Cache-Control': 'no-store' },
  });
}
