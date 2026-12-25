'use client';

import Link from 'next/link';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { asPortfolio, isCounted, isHeld, rateOf, totalsOf } from '@/components/features/stocks/shared/model';
import { useT } from '@/components/i18n/I18nProvider';
import { buttonVariants } from '@/components/ui/button';
import { Change } from '@/components/ui/Change';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { Loading, Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import styles from './home.module.css';
import { ModuleCard, ModuleError } from './ModuleShell';
import { useHomeData } from './useHomeData';

const SHOWN = 3;

/** 投資：市值、帳面損益和最大的三檔，算法和投資頁相同。沒有股價的不算進去，另外寫清楚。 */
export function Invest() {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
  const { data: reply, error, reload } = useHomeData<unknown>('/api/stocks');
  const data = asPortfolio(reply);
  const held = (data?.stocks ?? []).filter(isHeld);
  const priced = held.filter(isCounted).sort((a, b) => b.marketValueTwd - a.marketValueTwd);
  const totals = data && totalsOf(data);
  return (
    <ModuleCard id="invest" title={t('ui.home.invest.title')} link={{ href: '/stocks/portfolio', label: t('ui.home.invest.link') }} padded={false}>
      {!data ? (error ? <ModuleError error={error} onRetry={reload} /> : (
        <><Loading className="px-4 pb-2 tablet:px-5 desktop:px-6"><Skeleton className="h-8 w-40" /><Skeleton className="mt-1 h-[1.375rem] w-32" /></Loading><div className={styles.rows} data-wait=""><SkeletonRows count={SHOWN} /></div></>
      )) : !held.length ? (
        <EmptyState compact title={t('ui.home.invest.empty')} action={canWrite ? <Link href="/stocks/portfolio" className={buttonVariants({ variant: 'outline' })}>{t('ui.home.invest.add')}</Link> : undefined} />
      ) : (
        <>
          <div className="px-4 pb-2 tablet:px-5 desktop:px-6">
            <Money value={totals?.value ?? null} symbol fit className="type-amount-mid" />
            {priced.length > 0 && <p className="type-body mt-1 text-text2">{t('ui.home.invest.profit')} <Change value={totals?.book} percent={totals?.bookRate} className="font-semibold" /></p>}
            {held.length > priced.length && <p className="type-sub mt-1 text-warn">{t('ui.home.netWorth.unpriced', { count: held.length - priced.length })}</p>}
          </div>
          <ul className={`pb-2 ${styles.rows}`}>
            {priced.slice(0, SHOWN).map((stock) => (
              <li key={stock.id}>
                <Row
                  title={stock.name || stock.symbol} detail={stock.symbol} amount={<Money value={stock.marketValueTwd} />}
                  amountDetail={<Change percent={rateOf(stock)} />}
                />
              </li>
            ))}
          </ul>
        </>
      )}
    </ModuleCard>
  );
}
