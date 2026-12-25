'use client';

import type { ReactNode } from 'react';
import { Stale } from '@/components/features/home/Notices';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Card } from '@/components/ui/Card';
import { Loading, Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import styles from './tabs.module.css';
import type { Source } from './useRows';

/** 讀取中的樣子：上面一個大數字，下面一份清單。 */
export function InvestSkeleton() {
  const { t } = useT();
  return (
    <>
      <PageHeader title={t('ui.shell.nav.invest')} width="wide" />
      <div className={styles.page}>
        <Loading><Skeleton className="h-5 w-28" /><Skeleton className="mt-2 h-11 w-56" /><Skeleton className="mt-2 h-5 w-40" /></Loading>
        <Card padded={false} className="py-3"><SkeletonRows count={7} /></Card>
      </div>
    </>
  );
}

/**
 * 投資各分頁的外層。sources 都讀到才畫內容；更新失敗但有之前的內容時照樣顯示，上面寫一行說明。
 */
export function InvestPage({ sources, actions, children }: { sources: readonly Source<unknown>[]; actions?: ReactNode; children: () => ReactNode }) {
  const { t } = useT();
  const { timezone } = useActiveLedger();
  const failed = sources.filter((source) => source.error);
  const retry = () => failed.forEach((source) => source.reload());
  if (sources.some((source) => source.value === null)) {
    const broken = sources.find((source) => source.value === null && source.error);
    if (!broken) return <InvestSkeleton />;
    return <><PageHeader title={t('ui.shell.nav.invest')} width="wide" /><LoadErrorState error={broken.error} onRetry={retry} /></>;
  }
  return (
    <>
      <PageHeader title={t('ui.shell.nav.invest')} width="wide" actions={actions} />
      <div className={styles.page}>
        {failed.length > 0 && <Stale error={failed[0].error} at={Math.min(...failed.map((source) => source.at))} timezone={timezone} onRetry={retry} />}
        {children()}
      </div>
    </>
  );
}
