'use client';

import { TriangleAlert } from 'lucide-react';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { ApiResponseError, isNetworkError, loginUrl } from '@/lib/clientApi';
import { cn } from '@/lib/utils';

function StatePanel({ title, hint, children, className }: {
  title: ReactNode; hint: ReactNode; children?: ReactNode; className?: string;
}) {
  return (
    <div role="alert" className={cn('flex flex-col items-center rounded-card bg-surface px-6 py-10 text-center text-text', className)}>
      <span aria-hidden="true" className="mb-3 grid size-12 place-items-center rounded-pill bg-warn-soft text-warn">
        <TriangleAlert className="size-6" />
      </span>
      <p className="type-section">{title}</p>
      <p className="type-body mt-1 max-w-[26rem] text-balance text-text2">{hint}</p>
      {children && <div className="mt-4 flex flex-wrap justify-center gap-2">{children}</div>}
    </div>
  );
}

export interface ErrorStateProps {
  title?: ReactNode;
  /** 失敗的原因。給了會分辨是連不上網路，還是伺服器沒有回應。 */
  error?: unknown;
  /** 說明資料有沒有事、可以怎麼做。預設依 error 決定，都會說「資料都還在」。 */
  hint?: ReactNode;
  /** 給了才會有「再試一次」。 */
  onRetry?: () => void;
  className?: string;
}

/** 一塊內容讀不到時用。整頁的讀取失敗用 <LoadErrorState>，它會分辨登入過期與沒有權限。 */
export function ErrorState({ title, error, hint, onRetry, className }: ErrorStateProps) {
  const { t } = useT();
  return (
    <StatePanel title={title ?? t('ui.core.errorTitle')} hint={hint ?? t(!error ? 'ui.core.errorHint' : isNetworkError(error) ? 'asyncState.offlineHint' : 'asyncState.failedHint')} className={className}>
      {onRetry && <Button type="button" variant="outline" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}
    </StatePanel>
  );
}

export function ForbiddenState({ hint, onRetry }: { hint?: string; onRetry?: () => void }) {
  const { t } = useT();
  return (
    <StatePanel title={t('asyncState.forbiddenTitle')} hint={hint || t('asyncState.forbiddenHint')}>
      {onRetry && <Button type="button" variant="outline" onClick={onRetry}>{t('asyncState.retry')}</Button>}
      <Link href="/dashboard" className={buttonVariants({ variant: 'outline' })}>{t('asyncState.backHome')}</Link>
    </StatePanel>
  );
}

/** 讀取失敗時取代內容的畫面。登入過期、沒有權限、連不上網路、伺服器出錯，各有不同的說明。 */
export function LoadErrorState({ error, onRetry }: { error: unknown; onRetry: () => void }) {
  const { t } = useT();
  const status = error instanceof ApiResponseError ? error.status : 0;
  if (status === 401) {
    return (
      <StatePanel title={t('asyncState.expiredTitle')} hint={t('asyncState.expiredHint')}>
        <a href={loginUrl()} className={buttonVariants({ variant: 'outline' })}>{t('asyncState.goToLogin')}</a>
      </StatePanel>
    );
  }
  // 帳本 API 對非成員一律回 404，不透露帳本是否存在。
  if (status === 403 || status === 404) {
    return <ForbiddenState hint={(error as ApiResponseError).message} onRetry={onRetry} />;
  }
  // 連伺服器都沒連到才是網路的問題。伺服器有回應時叫人檢查網路，只會讓人白忙。
  const offline = isNetworkError(error);
  // 4xx 的訊息說明了要怎麼處理（例如缺少匯率），其餘錯誤只給一般說明。
  const hint = status >= 400 && status < 500 ? (error as ApiResponseError).message : t(offline ? 'asyncState.offlineHint' : 'asyncState.failedHint');
  return (
    <StatePanel title={t(offline ? 'asyncState.offlineTitle' : 'asyncState.failedTitle')} hint={hint}>
      <Button type="button" variant="outline" onClick={onRetry}>{t('asyncState.retry')}</Button>
    </StatePanel>
  );
}

/** 頁面標題加幾塊內容的載入畫面，先占住版面，避免資料到了才往下推。 */
export function PageSkeleton() {
  return (
    <Loading className="space-y-6">
      <Skeleton className="h-8 w-40" />
      <Skeleton className="h-24 w-full rounded-card" />
      <Skeleton className="h-96 w-full rounded-card" />
    </Loading>
  );
}
