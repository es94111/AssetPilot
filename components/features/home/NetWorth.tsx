'use client';

import Link from 'next/link';
import { Spark } from '@/components/charts';
import { useBox } from '@/components/charts/hooks';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Live } from '@/components/ui/Live';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { formatPercent } from '@/lib/money';
import type { HomeData, NetWorthHistory } from '@/types/api';
import { DebtRow } from './DebtRow';
import { useSay } from './format';
import { monthRange, transactionsHref } from './links';
import { ModuleCard } from './ModuleShell';
import type { Loaded } from './useHomeData';

type History = Loaded<NetWorthHistory> & { reload: () => void };

/** 總資產：現在多少、比上月底、近一年走勢、三種組成。 */
export function NetWorth({ home, history }: { home: HomeData | null; history: History }) {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
  const worth = home?.netWorth;
  const empty = worth && !worth.total && !worth.cash && !worth.stocks && !worth.debt && !worth.unpricedStocks && !worth.missingRates.length;
  return (
    <ModuleCard id="netWorth" title={t('ui.home.netWorth.title')} link={{ href: '/finance/accounts', label: t('ui.home.netWorth.accounts') }}>
      {!worth ? (
        <Loading>
          <Skeleton className="h-[2.375rem] w-48" /><Skeleton className="mt-1 h-[1.125rem] w-36" /><Skeleton className="mt-4 mb-3 h-[calc(72px+1.125rem)] w-full" />
          {[0, 1, 2].map((i) => <div key={i} className="flex h-11 items-center justify-between"><Skeleton className="w-24" /><Skeleton className="w-20" /></div>)}
        </Loading>
      ) : empty ? (
        <EmptyState compact title={t('ui.home.netWorth.empty')} action={canWrite ? <Link href="/finance/accounts" className={buttonVariants({ variant: 'outline' })}>{t('ui.home.netWorth.add')}</Link> : undefined} />
      ) : (
        <>
          <Live value={worth.total} of="worth" className="block"><Money value={worth.total} symbol fit className="type-amount-large" /></Live>
          <Trend history={history} />
          <dl className="-mb-2">
            <Part name={t('ui.home.netWorth.cash')} value={worth.cash} />
            <Part name={t('ui.home.netWorth.stocks')} value={worth.stocks} />
            <Part name={t('ui.home.netWorth.debt')} value={worth.debt} repay={canWrite && worth.debt < 0 ? home!.today : undefined} />
          </dl>
          <Missing worth={worth} className="mt-3 border-t border-line pt-3" />
        </>
      )}
    </ModuleCard>
  );
}

const PART = 'flex min-h-11 flex-wrap items-center justify-between gap-x-3 py-1.5';

function Part({ name, value, repay }: { name: string; value: number; /** 今天的日期。有給的話整列可以按，按了記錄還款。 */ repay?: string }) {
  const label = <span className="type-body text-text2">{name}</span>, amount = <Money value={value} className="type-amount-row ms-auto" />;
  if (repay) {
    return (
      <div className="border-t border-line">
        <dt className="sr-only">{name}</dt>
        <dd><DebtRow today={repay} name={label} className={`${PART} -mx-2 w-[calc(100%+1rem)] rounded-tag px-2 text-start hover:bg-surface2/60 active:bg-surface2`}>{amount}</DebtRow></dd>
      </div>
    );
  }
  return <div className={`${PART} border-t border-line`}><dt>{label}</dt><dd className="ms-auto">{amount}</dd></div>;
}

/** 哪些沒有算進總資產，直接寫出來，不讓人自己猜。 */
export function Missing({ worth, className }: { worth: HomeData['netWorth']; className?: string }) {
  const { t } = useT();
  if (!worth.unpricedStocks && !worth.missingRates.length) return null;
  return (
    <div className={className}>
      {worth.unpricedStocks > 0 && <p className="type-sub text-warn"><Link href="/stocks/portfolio" className="underline underline-offset-4">{t('ui.home.netWorth.unpriced', { count: worth.unpricedStocks })}</Link></p>}
      {worth.missingRates.length > 0 && <p className="type-sub text-warn"><Link href="/finance/accounts" className="underline underline-offset-4">{t('ui.home.netWorth.noRate', { currencies: worth.missingRates.join('、') })}</Link></p>}
    </div>
  );
}

const TREND = 'mt-4 mb-3 min-h-[calc(72px+1.125rem)]';

function Trend({ history: { data, error, reload } }: { history: History }) {
  const { t } = useT();
  const say = useSay();
  const { ref, width } = useBox<HTMLDivElement>();
  if (!data) {
    if (!error) return <Loading><Skeleton className="mt-1 h-[1.125rem] w-36" /><Skeleton className={`w-full ${TREND}`} /></Loading>;
    return (
      <div role="alert" className={`flex flex-col items-start justify-center gap-1 ${TREND}`}>
        <p className="type-body text-text2">{t('ui.home.netWorth.trendFailed')}</p>
        <button type="button" onClick={reload} className="type-body -mx-2 min-h-12 rounded-tag px-2 font-semibold text-accent-text">{t('ui.core.tryAgain')}</button>
      </div>
    );
  }
  // 開始記帳以前都是 0，不畫。
  const first = data.points.findIndex((point) => point.total !== 0);
  const points = first < 0 ? [] : data.points.slice(first), now = points.at(-1), before = points.at(-2);
  // 缺股價的月份會突然少一截。今天是完整的，就只和完整的月份比。
  const usable = (point: { complete: boolean }) => point.complete || !now?.complete;
  if (!now || !before) return <p className="type-sub mt-1 mb-4 text-text2">{t('ui.home.netWorth.firstMonth')}</p>;
  const diff = now.total - before.total, percent = before.total > 0 ? (diff / before.total) * 100 : null;
  const signed = percent === null ? '' : `${diff > 0 ? '+' : diff < 0 ? '−' : ''}${formatPercent(Math.abs(percent))}`;
  const month = (date: string) => t('ui.chart.month', { month: Number(date.slice(5, 7)) });
  return (
    <>
      <p className="type-sub mt-1 min-h-[1.125rem] text-text2">
        {usable(before) && <>{t('ui.home.netWorth.versus')} <Money value={diff} sign="always" className="font-semibold text-text" />{signed && `（${signed}）`}</>}
      </p>
      <div ref={ref} className={TREND}>
        {width > 0 && (
          <Spark
            width={width} height={68} values={points.map((point) => (usable(point) ? point.total : null))}
            label={t('ui.home.netWorth.trend', { from: month(points[0].date), start: say(points[0].total), to: month(now.date), end: say(now.total) })}
          />
        )}
        <div className="type-sub mt-1 flex justify-between text-text2" aria-hidden="true">
          <span>{month(points[0].date)} <Money value={points[0].total} format="short" /></span><span>{month(now.date)}</span>
        </div>
      </div>
    </>
  );
}

/** 手機第一屏：結餘和總資產並排。總資產關掉，或主數字已經是結餘時，換成支出。 */
export function Balance({ home, showWorth }: { home: HomeData | null; showWorth: boolean }) {
  const { t } = useT();
  const plain = home && (!home.budget || !home.current);
  const range = home ? monthRange(home.yearMonth) : { from: '', to: '' };
  const spent = { label: t(home?.current === false ? 'ui.home.balance.expensePast' : 'ui.home.balance.expense'), value: home?.expense, href: transactionsHref(range, 'expense') };
  const net = { label: t('ui.home.balance.net'), value: home?.net, href: transactionsHref(range) };
  const earned = { label: t(home?.current === false ? 'ui.home.balance.incomePast' : 'ui.home.balance.income'), value: home?.income, href: transactionsHref(range, 'income') };
  const worth = { label: t('ui.home.netWorth.title'), value: home?.netWorth.total, href: '/finance/accounts' };
  const cells = showWorth ? [plain ? spent : net, worth] : plain ? [earned, spent] : [net, spent];
  return (
    <Card padded={false} data-home-balance="">
      <div className="grid grid-cols-2 divide-x divide-line py-3">
        {cells.map(({ label, value, href }) => home ? (
          <Link key={label} href={href} className="block min-w-0 px-4 active:bg-surface2">
            <span className="type-sub block text-text2">{label}</span>
            <Money value={value} fit className="type-section mt-0.5 font-semibold" />
          </Link>
        ) : <div key={label} className="px-4"><span className="type-sub block text-text2">{label}</span><Skeleton className="mt-0.5 h-6 w-24" /></div>)}
      </div>
      {home && showWorth && <Missing worth={home.netWorth} className="mx-4 border-t border-line py-2" />}
    </Card>
  );
}
