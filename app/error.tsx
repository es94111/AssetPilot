'use client';

import { useEffect } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { StopPage } from '@/components/public/Stop';
import { Button, buttonVariants } from '@/components/ui/button';
import { captureClientException } from '@/lib/sentryClientCapture';

export default function Error({
  error,
  retry,
}: {
  error: Error & { digest?: string };
  retry: () => void;
}) {
  const { t } = useT();
  useEffect(() => {
    // 路由層級錯誤邊界攔下的錯誤不會進 global-error 或 onRequestError，
    // 須在此上報（未啟用 Sentry 時 captureClientException 為 no-op）。
    captureClientException(error);
    console.error('[app] route rendering failed', error);
  }, [error]);

  return (
    <div role="alert">
      <StopPage title={t('ui.outside.error.title')} hint={t('ui.outside.error.hint')}>
        <Button type="button" size="lg" onClick={() => retry()}>{t('ui.outside.error.retry')}</Button>
        {/* 畫面已經壞掉，用一般連結整頁重新載入。 */}
        <a href="/" className={buttonVariants({ size: 'lg', variant: 'outline' })}>{t('ui.outside.error.home')}</a>
      </StopPage>
    </div>
  );
}
