'use client';

// app/global-error.tsx — 根版面層級錯誤邊界。
// 必須自行輸出 <html>／<body>；錯誤上報 Sentry（未設定 DSN 時 SDK 停用，
// captureClientException 為 no-op）。樣子和 app/error.tsx 相同，但這裡沒有譯文可以用，文字直接寫。

import { useEffect } from 'react';
import { StopPage } from '@/components/public/Stop';
import { Button } from '@/components/ui/button';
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
        <StopPage title="服務暫時無法使用" hint="系統發生未預期的錯誤，你的資料都還在。過一會兒重新載入這一頁。">
          <Button type="button" size="lg" onClick={() => retry()}>重新載入</Button>
        </StopPage>
      </body>
    </html>
  );
}
