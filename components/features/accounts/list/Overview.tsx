'use client';

import Link from 'next/link';
import type { ReactNode } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import type { HomeData } from '@/types/api';
import { Missing } from '../../home/NetWorth';
import type { Loaded } from '../../home/useHomeData';
import { cashElsewhere, type Account, type Rates } from '../model';
import { useWords } from '../words';

/** 我總共有多少。數字直接用首頁的那一份，兩頁才會完全相同；沒有算進去的都寫出來。 */
export function Overview({ home, accounts, rates }: { home: Loaded<HomeData> & { reload: () => void }; accounts: Account[] | null; rates: Rates['rates'] }) {
  const { t, say } = useWords();
  const worth = home.data?.netWorth;
  if (!worth && home.error) {
    return <ErrorState className="py-6" title={t('ui.accounts.total.failed')} error={home.error} onRetry={home.reload} />;
  }
  const { securities, other, prepaid } = cashElsewhere(accounts ?? [], rates);
  const inside = [
    securities !== 0 && t('ui.accounts.total.inSecurities', { amount: say(securities) }),
    other !== 0 && t('ui.accounts.total.inOther', { amount: say(other) }),
    prepaid !== 0 && t('ui.accounts.total.inPrepaid', { amount: say(prepaid) }),
  ].filter(Boolean);
  const excluded = (accounts ?? []).filter((account) => account.excludeFromTotal);
  return (
    <section className="acct-total" aria-labelledby="acct-total" data-accounts-total={worth ? 'ready' : 'loading'}>
      <div className="acct-total-main">
        <h2 id="acct-total" className="type-body text-text2">{t('ui.home.netWorth.title')}</h2>
        {worth ? <Money value={worth.total} symbol fit className="type-hero-mobile" /> : <Loading className="type-hero-mobile"><Skeleton className="inline-block h-[0.9em] w-64 max-w-full align-middle" /></Loading>}
      </div>
      <dl className="acct-parts">
        <Part name={t('ui.home.netWorth.cash')} value={worth?.cash} hint={inside.length ? t('ui.accounts.total.inside', { list: inside.join('、') }) : undefined} />
        <Part name={t('ui.accounts.total.stocks')} value={worth?.stocks} hint={worth && worth.stocks !== 0 ? <Link href="/stocks/portfolio" className="acct-hint-link">{t('ui.accounts.total.stocksHint')}</Link> : undefined} />
        <Part name={t('ui.accounts.total.debt')} value={worth?.debt} hint={worth && worth.debt !== 0 ? t('ui.accounts.total.debtHint') : undefined} />
      </dl>
      {worth && (excluded.length > 0 || worth.unpricedStocks > 0 || worth.missingRates.length > 0) && (
        <div className="acct-total-notes">
          {excluded.length > 0 && <p className="type-sub text-text2">{excluded.length > 3
            ? t('ui.accounts.total.excludedMany', { names: excluded.slice(0, 3).map(({ name }) => name).join('、'), count: excluded.length })
            : t('ui.accounts.total.excluded', { names: excluded.map(({ name }) => name).join('、') })}</p>}
          <Missing worth={worth} />
        </div>
      )}
    </section>
  );
}

function Part({ name, value, hint }: { name: string; value: number | undefined; hint?: ReactNode }) {
  return (
    <div>
      <dt className="type-body text-text2">{name}</dt>
      <dd>{value === undefined ? <Skeleton className="ms-auto h-6 w-20 tablet:ms-0" /> : <Money value={value} className="acct-part-value" />}</dd>
      {hint && <dd className="acct-part-hint type-sub text-text2">{hint}</dd>}
    </div>
  );
}
