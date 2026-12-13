'use client';

// app/global-error.tsx — 根版面層級錯誤邊界。
// 必須自行輸出 <html>／<body>；錯誤上報 Sentry（未設定 DSN 時 SDK 停用，
// captureClientException 為 no-op）。文案比照 app/error.tsx 的既有寫法。

import { useEffect } from 'react';
import { captureClientException } from '@/lib/sentryClientCapture';

export default function GlobalError({
  error,
  retry,
}: {
  error: Error & { digest?: string };
  retry: () => void;
}) {
  useEffect(() => {
    captureClientException(error);
    console.error('[app] root rendering failed', error);
  }, [error]);

  return (
    <html lang="zh-Hant-TW">
      <body>
        <main className="flex min-h-dvh items-center justify-center bg-slate-950 px-6 text-center text-white">
          <div className="max-w-md">
            <p className="text-sm font-semibold uppercase tracking-[0.24em] text-sky-300">
              AssetPilot
            </p>
            <h1 className="mt-4 text-3xl font-semibold">服務暫時無法使用</h1>
            <p className="mt-4 leading-7 text-slate-300">
              系統發生未預期錯誤，正在自動重試。稍後請重新載入此頁面。
            </p>
            <button
              type="button"
              onClick={() => retry()}
              className="mt-8 rounded-2xl bg-white px-5 py-3 font-medium text-slate-950 transition hover:bg-slate-200"
            >
              重新載入
            </button>
          </div>
        </main>
      </body>
    </html>
  );
}
