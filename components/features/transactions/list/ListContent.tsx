'use client';

import { CloudOff, TriangleAlert } from 'lucide-react';
import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { ListMotion } from '@/components/ui/ListMotion';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { ApiResponseError } from '@/lib/clientApi';
import { Welcome } from '../../home/Welcome';
import { previousMonth } from './filters';
import type { ListProps } from './listProps';
import TransactionCards from './TransactionCards';
import TransactionTable from './TransactionTable';
import { useNeverRecorded } from './useNeverRecorded';
import type { useTransactionList } from './useTransactionList';

function useOffline() {
  const [offline, setOffline] = useState(false);
  useEffect(() => {
    const update = () => setOffline(navigator.onLine === false);
    update();
    window.addEventListener('online', update);
    window.addEventListener('offline', update);
    return () => { window.removeEventListener('online', update); window.removeEventListener('offline', update); };
  }, []);
  return offline;
}

type Props = Omit<ListProps, 'rows' | 'days'> & {
  list: ReturnType<typeof useTransactionList>;
  desktop: boolean; selecting: boolean;
  /** 正在看的月份，例如 `2026-12`；不是一整個月時是空字串。 */
  month: string;
  /** 除了月份沒有別的條件。 */
  onlyMonth: boolean; filtered: boolean; dated: boolean;
  onPreviousMonth: () => void; onAllDates: () => void; onClearFilters: () => void; onAdd: () => void;
};

/** `12`，不是今年時寫 `2025 年 12`，後面都接「月」。 */
const monthNameOf = (today: string) => (date: string) => {
  const [year, month] = date.split('-').map(Number);
  return date.slice(0, 4) === today.slice(0, 4) ? String(month) : `${year} 年 ${month}`;
};

/** 清單本身，加上讀取中、讀不到、沒有資料的樣子。 */
export default function ListContent({ list, desktop, selecting, month, onlyMonth, filtered, dated, onPreviousMonth, onAllDates, onClearFilters, onAdd, ...props }: Props) {
  const { t } = useT();
  const offline = useOffline();
  const { data, stale, loading, loadingMore, moreFailed, error, reload, loadMore } = list;
  const retry = () => void reload();
  const monthName = monthNameOf(props.today);
  const never = useNeverRecorded(onlyMonth && !!data && !stale && data.total === 0, data?.revision ?? 0);

  // 換了條件又讀不到時，舊的內容不符合新的條件，不能留著。
  if (error && (!data || stale)) {
    const refused = error instanceof ApiResponseError && error.status >= 400 && error.status < 500 ? error.message : '';
    return <ErrorState className="shadow-card" title={t(offline ? 'ui.tx.offlineTitle' : 'ui.tx.failedTitle')} hint={refused || t(offline ? 'ui.tx.offlineHint' : 'ui.core.errorHint')} onRetry={retry} />;
  }
  const nothing = !!data && data.rows.length === 0 && !stale;
  // 還不知道是不是新的帳本時先等一下，才不會先說這個月沒有交易，馬上又換掉。
  if (!data || (nothing && onlyMonth && never === null)) return <Card padded={false}><SkeletonRows count={8} /></Card>;

  const earlier = month && previousMonth(month).dateFrom;
  const toPrevious = earlier && <Button type="button" variant="outline" onClick={onPreviousMonth}>{t('ui.tx.seeMonth', { month: monthName(earlier) })}</Button>;
  const Notice = offline ? CloudOff : TriangleAlert;
  const left = data.total - data.rows.length;
  const emptyTitle = onlyMonth ? t('ui.tx.emptyMonth', { month: monthName(month) }) : t(filtered ? 'ui.tx.noResult' : 'ui.tx.empty');
  return (
    <>
      {!!error && (
        <div role="alert" className="tx-notice">
          <Notice strokeWidth={1.75} aria-hidden="true" className="size-5 shrink-0 text-warn" />
          <p>{t(offline ? 'ui.tx.offlineKept' : 'ui.tx.failedKept')}</p>
          <Button type="button" variant="outline" loading={loading} onClick={retry}>{t('ui.core.tryAgain')}</Button>
        </div>
      )}
      {nothing && onlyMonth && never ? <Welcome id="transaction-list" tabIndex={-1} role="region" aria-label={t('ui.tx.empty')} /> : nothing ? (
        // 和清單用同一個 id：刪到沒有了，焦點就停在這段說明上。
        <Card id="transaction-list" tabIndex={-1} role="region" aria-label={emptyTitle}>
          {onlyMonth ? (
            <EmptyState
              title={emptyTitle}
              action={<>{props.canWrite && <Button type="button" onClick={onAdd}>{t('ui.shell.add')}</Button>}{toPrevious}</>}
            />
          ) : filtered ? (
            <EmptyState
              title={emptyTitle} hint={t(dated ? 'ui.tx.noResultDated' : 'ui.tx.noResultHint')}
              action={<>
                {dated && <Button type="button" variant="outline" onClick={onAllDates}>{t('ui.tx.seeAllDates')}</Button>}
                <Button type="button" variant="outline" onClick={onClearFilters}>{t('ui.tx.clearFilters')}</Button>
              </>}
            />
          ) : (
            <EmptyState title={emptyTitle} hint={t(props.canWrite ? 'ui.tx.emptyHint' : 'ui.tx.emptyReadOnly')} action={props.canWrite && <Button type="button" onClick={onAdd}>{t('ui.shell.add')}</Button>} />
          )}
        </Card>
      ) : (
        <div id="transaction-list" tabIndex={-1} role="region" aria-label={t('ui.tx.tableName')} aria-busy={loading || undefined} data-stale={stale || undefined} className="tx-list">
          <ListMotion version={data.revision} scope={data.key}>
            {desktop
              ? <Card padded={false}><TransactionTable {...props} rows={data.rows} days={data.days} /></Card>
              : <TransactionCards {...props} rows={data.rows} days={data.days} selecting={selecting} />}
          </ListMotion>
        </div>
      )}
      {left <= 0 && data.rows.length > 0 && !stale && !error && toPrevious && <div className="tx-more">{toPrevious}</div>}
      {left > 0 && !stale && !error && (
        <div className="tx-more">
          {moreFailed && <p role="alert">{t('ui.tx.moreFailed')}</p>}
          <Button type="button" variant="outline" loading={loadingMore} onClick={loadMore}>{t('ui.tx.loadMore')}</Button>
          <p className="type-sub text-text2">{t('ui.tx.shown', { shown: data.rows.length.toLocaleString('zh-TW'), total: data.total.toLocaleString('zh-TW') })}</p>
        </div>
      )}
    </>
  );
}
