'use client';

import { ChevronDown, RefreshCw } from 'lucide-react';
import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Change } from '@/components/ui/Change';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { cn } from '@/lib/utils';
import { Gain, useDayName } from '../shared/Figures';
import { type Portfolio, type Totals } from '../shared/model';
import styles from './invest.module.css';

function Term({ sign, label, children }: { sign?: string; label: string; children: ReactNode }) {
  return (
    <div className={styles.term} data-sign={sign}><dt className="type-sub text-text2">{label}</dt><dd>{children}</dd></div>
  );
}

/** 總報酬＝帳面＋已賣出＋已領股利。三項加起來一定等於總報酬。 */
function Equation({ totals }: { totals: Totals }) {
  const { t } = useT();
  return (
    <dl className={styles.equation} data-testid="total-return">
      <Term label={t('ui.invest.totalReturn')}><Gain value={totals.total} className="type-amount-mid" /></Term>
      <Term sign="＝" label={t('ui.invest.book')}><Gain plain value={totals.book} className={styles.part} /></Term>
      <Term sign="＋" label={t('ui.invest.realized')}><Gain plain value={totals.realized} className={styles.part} /></Term>
      <Term sign="＋" label={t('ui.invest.dividends')}><Gain plain value={totals.dividends} className={styles.part} /></Term>
    </dl>
  );
}

/** 頁首：總市值、今天漲跌，以及總報酬是怎麼來的。 */
export function Summary({ portfolio, totals, today, asking, refresh }: {
  portfolio: Portfolio; totals: Totals; today: string;
  /** 伺服器還在查今天的漲跌。這時的合計只有一部分，先不寫。 */
  asking: boolean;
  /** 更新股價。檢視者沒有。 */
  refresh: { busy: boolean; run: () => void } | null;
}) {
  const { t } = useT();
  const dayName = useDayName(today);
  const { dayChangeComplete, dayDate } = portfolio.portfolioSummary;
  const missing = [
    totals.unpriced > 0 && t('ui.invest.unpriced', { count: totals.unpriced }),
    totals.unrated > 0 && t('ui.invest.unrated', { count: totals.unrated }),
  ].filter(Boolean);
  const cost = (
    <p className="type-sub flex flex-wrap gap-x-4 text-text2">
      <span>{t('ui.invest.cost')} <Money value={totals.cost} /></span>
      <span>{t('ui.invest.bookRate')} <Change percent={totals.bookRate} /></span>
      {totals.realized === null && <span>{t('ui.invest.realizedUnknown')}</span>}
    </p>
  );
  return (
    <section aria-label={t('ui.invest.summary')} className={styles.summary}>
      <div className={styles.worth}>
        <p className="type-body font-medium text-text2">{t('ui.invest.value')}</p>
        <p className={styles.total} data-testid="total-value"><Money value={totals.value} symbol fit /></p>
        <div className="flex flex-wrap items-center gap-x-3">
          {totals.held > 0 && (
            <p className="type-body min-w-0 flex-1 basis-40">
              {asking ? <span className="text-text2">{t('ui.invest.dayPending')}</span> : totals.day !== null ? (
                <>
                  <Change value={totals.day} percent={totals.dayPercent} className="font-semibold" />
                  <span className="ms-2 text-text2">{dayName(dayDate)}</span>
                  {(dayChangeComplete === false || (dayChangeComplete && totals.unrated > 0)) && <span className="type-sub block text-warn">{totals.dayUnknown ? t('ui.invest.dayPartial', { count: totals.dayUnknown }) : t('ui.invest.dayPartialUnknown')}</span>}
                </>
              ) : <span className="text-text2">{t('ui.invest.dayMissing')}</span>}
            </p>
          )}
          {refresh && totals.held > 0 && (
            <Button type="button" variant="ghost" size="sm" className="-mx-2 px-2" aria-disabled={refresh.busy || undefined} aria-busy={refresh.busy || undefined} onClick={refresh.run}>
              <RefreshCw aria-hidden="true" strokeWidth={1.75} className={cn(refresh.busy && 'animate-spin')} />{t(refresh.busy ? 'ui.invest.refreshing' : 'ui.invest.refresh')}
            </Button>
          )}
        </div>
        {missing.length > 0 && <p className="type-sub text-warn" data-testid="not-counted">{missing.join('；')}</p>}
      </div>
      <div className={styles.wideOnly}><Equation totals={totals} />{cost}</div>
      <Card padded={false} className={styles.phoneOnly}>
        <details className="group">
          <summary className="flex min-h-16 cursor-pointer list-none items-center gap-x-3 px-4 py-2 focus-visible:-outline-offset-2 [&::-webkit-details-marker]:hidden">
            <span className="flex min-w-0 flex-1 flex-wrap items-center gap-x-3"><span className="min-w-0 flex-1 basis-32"><span className="type-row block">{t('ui.invest.totalReturn')}</span><span className="type-sub block text-text2">{t('ui.invest.totalReturnParts')}</span></span>
            <Gain value={totals.total} className="type-amount-mid ms-auto" /></span>
            <ChevronDown aria-hidden="true" className="size-4 shrink-0 text-text2 transition-transform duration-[var(--m-expand)] group-open:rotate-180" />
          </summary>
          <dl className="grid gap-1.5 border-t border-line px-4 pt-3">
            {([['book', totals.book], ['realized', totals.realized], ['dividends', totals.dividends]] as const).map(([key, value]) => (
              <div key={key} className="flex flex-wrap justify-between gap-x-4"><dt className="type-body text-text2">{t(`ui.invest.${key}`)}</dt><dd className="type-amount-row ms-auto"><Gain plain value={value} /></dd></div>
            ))}
          </dl>
          <div className="px-4 pt-2 pb-4">{cost}</div>
        </details>
      </Card>
    </section>
  );
}

export function SummarySkeleton() {
  return (
    <Loading className={styles.summary}>
      <div className={styles.worth}><Skeleton className="h-5 w-16" /><Skeleton className="mt-2 h-11 w-56" /><Skeleton className="mt-2 h-5 w-32" /></div>
      <Skeleton className="h-16 w-full rounded-card desktop:w-96" />
    </Loading>
  );
}
