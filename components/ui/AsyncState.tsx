'use client';

import Link from 'next/link';
import type { ReactNode } from 'react';
import { KawaiiEmptyState } from '@/components/icons/KawaiiIcons';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { ApiResponseError, loginUrl } from '@/lib/clientApi';

function StatePanel({ title, hint, children }: { title: string; hint: string; children: ReactNode }) {
  return (
    <div role="alert" className="empty-state kawaii-stitch">
      <KawaiiEmptyState variant="cat" size={112} aria-hidden="true" />
      <p className="empty-state-title">{title}</p>
      <p className="empty-state-hint">{hint}</p>
      <div className="mt-4">{children}</div>
    </div>
  );
}

export function ForbiddenState({ hint, onRetry }: { hint?: string; onRetry?: () => void }) {
  const { t } = useT();
  return (
    <StatePanel title={t('asyncState.forbiddenTitle')} hint={hint || t('asyncState.forbiddenHint')}>
      <div className="flex flex-wrap justify-center gap-2">
        {onRetry && <Button type="button" variant="outline" onClick={onRetry}>{t('asyncState.retry')}</Button>}
        <Link href="/dashboard" className={buttonVariants({ variant: 'outline' })}>{t('asyncState.backHome')}</Link>
      </div>
    </StatePanel>
  );
}

/** 讀取失敗時取代內容的畫面。登入過期、沒有權限與一般失敗各有不同的說明和按鈕。 */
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
  // 4xx 的訊息說明了要怎麼處理（例如缺少匯率），其餘錯誤只給一般說明。
  const hint = status >= 400 && status < 500 ? (error as ApiResponseError).message : t('asyncState.failedHint');
  return (
    <StatePanel title={t('asyncState.failedTitle')} hint={hint}>
      <Button type="button" variant="outline" onClick={onRetry}>{t('asyncState.retry')}</Button>
    </StatePanel>
  );
}

/** 頁面標題加幾塊內容的載入畫面，先占住版面，避免資料到了才往下推。 */
export function PageSkeleton() {
  const { t } = useT();
  return (
    <div className="space-y-6" aria-busy="true">
      <span className="sr-only" role="status">{t('common.loading')}</span>
      <div className="flex items-center gap-3" aria-hidden="true">
        <div className="ui-skeleton h-11 w-11 shrink-0 rounded-2xl" />
        <div className="ui-skeleton h-8 w-40" />
      </div>
      <div className="ui-skeleton h-24 w-full rounded-2xl" aria-hidden="true" />
      <div className="ui-skeleton h-96 w-full rounded-2xl" aria-hidden="true" />
    </div>
  );
}
