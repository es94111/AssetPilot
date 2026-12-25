'use client';

import { useEffect } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { captureClientException } from '@/lib/sentryClientCapture';

/** 一頁的畫面壞掉時只換掉中間的內容，旁邊的導覽還能用。換到別頁就會恢復。 */
export default function ShellError({ error, retry }: { error: Error & { digest?: string }; retry: () => void }) {
  useEffect(() => {
    captureClientException(error);
    console.error('[app] page rendering failed', error);
  }, [error]);
  return <ErrorState onRetry={() => retry()} />;
}
