'use client';

import { Download, Ellipsis } from 'lucide-react';
import Link from 'next/link';
import { useMemo } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { buttonVariants, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { SelectField } from '@/components/ui/Field';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { PerformanceFilters } from './performance/Filters';
import { Breakdown, Flows, Rates, Trend, Verdict } from './performance/ReportSections';
import { asReport, readRange, type Range } from './performance/report';
import { InvestPage } from './shared/InvestPage';
import { Menu } from './shared/Menu';
import { stockName } from './shared/records';
import styles from './shared/tabs.module.css';
import { useDownload } from './shared/useDownload';
import { usePortfolio } from './shared/useRows';
import { useToday } from './shared/useToday';
import { useUrlState } from './shared/useUrlState';

const FEW_MISSING = 5;

/** 績效：先說比大盤多賺或少賺多少，再給圖和數字。算法都在伺服器。 */
export default function PerformanceClient() {
  const { t } = useT();
  const { canWrite, timezone } = useActiveLedger();
  const today = useToday(timezone);
  const portfolio = usePortfolio();
  const [params, set] = useUrlState();
  const { busy, download } = useDownload();

  const market = (params.get('market') ?? '').toUpperCase() === 'US' ? 'US' : 'TW', base = /^[A-Z]{3}$/.test(params.get('baseCurrency') ?? '') ? params.get('baseCurrency')! : '';
  const range = readRange(params.get('period'), params.get('from'), params.get('to'), today || '2000-01-01');
  const query = new URLSearchParams({ market, from: range.from, to: range.to, ...(base && { baseCurrency: base }) }).toString();
  const loaded = useHomeData<unknown>(today && portfolio.value?.stocks.length ? `/api/stock-performance?${query}` : null);
  const report = useMemo(() => asReport(loaded.data), [loaded.data]);
  const failed = !report && !loaded.loading ? loaded.error ?? new Error('unexpected response') : null;

  const stocks = portfolio.value?.stocks ?? [], names = useMemo(() => new Map((portfolio.value?.stocks ?? []).map((stock) => [stock.id, stockName(stock)])), [portfolio.value]);
  const currencies = report?.availableCurrencies?.length ? report.availableCurrencies : ['TWD', 'USD'];
  const missing = report?.missingPrices ?? [];
  const setRange = (next: Range) => set(next.period === 'custom' ? { period: 'custom', from: next.from, to: next.to } : { period: next.period === '1y' ? '' : next.period, from: '', to: '' });
  const period = range.period === 'custom' ? `${range.from.replaceAll('-', '/')}－${range.to.replaceAll('-', '/')}` : t(`ui.invest.perf.long.${range.period}`);
  const icon = { strokeWidth: 1.75 };

  return (
    <InvestPage
      sources={[portfolio]}
      actions={(
        <Menu
          title={t('ui.invest.more')} trigger={<IconButton label={t('ui.invest.more')} icon={<Ellipsis />} />}
          actions={(['csv', 'xlsx'] as const).map((format) => ({ id: format, label: t(format === 'csv' ? 'ui.invest.list.export' : 'ui.invest.perf.exportXlsx'), hint: period, icon: <Download {...icon} />, disabled: busy || !report, onPick: () => void download(`/api/stock-performance?${query}&format=${format}`) }))}
        />
      )}
    >
      {() => !stocks.length ? <Card><EmptyState title={t('ui.invest.perf.empty')} hint={canWrite ? t('ui.invest.perf.emptyHint') : undefined} action={canWrite ? <Link href="/stocks/portfolio" className={buttonVariants({ variant: 'outline' })}>{t('ui.invest.div.toHoldings')}</Link> : undefined} /></Card> : (
        <>
          <PerformanceFilters market={market} range={range} today={today} onMarket={(next) => set({ market: next === 'US' ? 'US' : '' })} onRange={setRange} />
          {report ? (
            <>
              <Verdict report={report} period={period} />
              {missing.length > 0 && (
                <div className="type-body rounded-control bg-warn-soft px-4 py-3 forced-colors:border" role="note" data-testid="missing-prices">
                  <p>{t('ui.invest.perf.missing')}</p>
                  <p className="type-sub text-text2 [overflow-wrap:anywhere]">{missing.slice(0, FEW_MISSING).map((item) => `${item.symbol}（${item.date.replaceAll('-', '/')}）`).join('、')}{missing.length > FEW_MISSING && t('ui.invest.perf.missingMore', { count: missing.length })}</p>
                </div>
              )}
              <div className={styles.report}>
                <Trend report={report} updating={loaded.loading} />
                <div className={styles.sections}>
                  <Rates report={report} />
                  <Breakdown report={report} />
                  <SelectField label={t('ui.invest.perf.convert')} hint={t('ui.invest.perf.convertHint')} value={base} onChange={(event) => set({ baseCurrency: event.target.value })} options={[{ value: '', label: t('ui.invest.perf.noConvert') }, ...currencies.map((currency) => ({ value: currency, label: currency }))]} />
                </div>
                <Flows key={query} report={report} today={today} names={names} />
              </div>
            </>
          ) : failed ? <LoadErrorState error={failed} onRetry={loaded.reload} /> : (
            <Loading className={styles.sections}>
              <Skeleton className="h-5 w-24" /><Skeleton className="h-9 w-72 max-w-full" />
              <div className={styles.columns} data-lead="main"><Skeleton className="h-96 w-full rounded-card" /><Skeleton className="h-96 w-full rounded-card" /></div>
            </Loading>
          )}
        </>
      )}
    </InvestPage>
  );
}
