'use client';

import { useMemo, useState, type ReactNode } from 'react';
import { Line } from '@/components/charts';
import { useT } from '@/components/i18n/I18nProvider';
import { Card, CardHeader } from '@/components/ui/Card';
import { Change } from '@/components/ui/Change';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { useHideAmounts } from '@/lib/displayPreferences';
import { formatPercent } from '@/lib/money';
import { Fact, Gain } from '../shared/Figures';
import { PreviewLine } from '../shared/FormParts';
import { shortDay } from '../shared/Months';
import { foreign } from '../shared/records';
import { num, percent, trendLines, verdictOf, type PerformanceReport } from './report';

/** 頁首的一句話，以及自己和大盤各是多少。 */
export function Verdict({ report, period }: { report: PerformanceReport; period: string }) {
  const { t } = useT();
  const verdict = verdictOf(report), symbol = report.benchmark?.meta.symbol ?? '', currency = foreign(report.currency);
  const mine = percent(report.twr?.twr), theirs = report.benchmark?.available ? percent(report.benchmark.return) : null;
  return (
    <section aria-label={t('ui.invest.perf.result')} data-testid="verdict">
      <p className="type-body font-medium text-text2">{period}</p>
      <p className="type-title text-[1.75rem]! leading-9! text-balance">
        {verdict.kind === 'more' || verdict.kind === 'less'
          ? <>{t(verdict.kind === 'more' ? 'ui.invest.perf.more' : 'ui.invest.perf.less', { symbol })} <span className={`whitespace-nowrap tabular-nums ${verdict.kind === 'more' ? 'text-up' : 'text-down'}`}>{t('ui.invest.perf.points', { points: verdict.points.toFixed(1) })}</span></>
          : verdict.kind === 'same' ? t('ui.invest.perf.same', { symbol })
            : verdict.kind === 'alone' ? <>{t(verdict.gain < 0 ? 'ui.invest.perf.lost' : 'ui.invest.perf.earned')} <Money value={Math.abs(verdict.gain)} currency={currency} symbol className={verdict.gain < 0 ? 'text-down' : verdict.gain > 0 ? 'text-up' : undefined} /></>
              : t('ui.invest.perf.unknown')}
      </p>
      {mine !== null && theirs !== null && <p className="type-body mt-1 text-text2 tabular-nums">{t('ui.invest.perf.compare', { mine: signed(mine), symbol, theirs: signed(theirs) })}</p>}
      {report.benchmark && !report.benchmark.available && <p className="type-body mt-1 text-text2">{t(report.benchmark.reason === 'fetch-failed' ? 'ui.invest.perf.benchmarkFailed' : 'ui.invest.perf.benchmarkMissing', { symbol })}</p>}
    </section>
  );
}
const signed = (value: number) => `${value > 0 ? '+' : value < 0 ? '−' : ''}${formatPercent(value)}`;

/** 一個報酬率加一句白話說明。 */
function Rate({ label, value, children }: { label: string; value: number | null; children: ReactNode }) {
  return (
    <div className="min-w-0">
      <dt className="type-row font-semibold">{label}</dt>
      <dd className="type-amount-mid my-0.5"><Change percent={value} /></dd>
      <dd className="type-sub text-text2">{children}</dd>
    </div>
  );
}

export function Rates({ report }: { report: PerformanceReport }) {
  const { t } = useT();
  const { xirr, twr, benchmark } = report, symbol = benchmark?.meta.symbol ?? '';
  return (
    <Card aria-labelledby="rates-title">
      <CardHeader id="rates-title" title={t('ui.invest.perf.rates')} />
      <dl className="grid gap-5 tablet:max-desktop:grid-cols-3">
        <Rate label={t('ui.invest.perf.twr')} value={percent(twr?.twr)}>{t('ui.invest.perf.twrHint')}{twr?.status === 'incomplete' && <span className="block text-warn">{t('ui.invest.perf.incomplete')}</span>}</Rate>
        <Rate label={t('ui.invest.perf.xirr')} value={xirr?.status === 'ok' ? percent(xirr.rate) : null}>{t('ui.invest.perf.xirrHint')}{xirr?.status !== 'ok' && <span className="block">{t('ui.invest.perf.xirrMissing')}</span>}</Rate>
        <Rate label={t('ui.invest.perf.benchmark', { symbol })} value={benchmark?.available ? percent(benchmark.return) : null}>{t('ui.invest.perf.benchmarkHint')}</Rate>
      </dl>
    </Card>
  );
}

/** 市值和投入的錢，兩條線中間就是賺賠。 */
export function Trend({ report, updating }: { report: PerformanceReport; updating: boolean }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const { dates, values, paid, exact } = useMemo(() => trendLines(report), [report]);
  const series = useMemo(() => [{ id: 'value', name: t('ui.invest.marketValue'), values }, { id: 'paid', name: t('ui.invest.perf.paidIn'), values: paid, dashed: true }], [values, paid, t]);
  return (
    <Card>
      <CardHeader title={t('ui.invest.perf.trend')} />
      <Line dates={dates} series={series} currency={foreign(report.currency)} hidden={hidden} updating={updating} emptyText={t('ui.invest.perf.noTrend')} />
      {exact && <p className="type-sub mt-3 text-text2">{t('ui.invest.perf.trendHint')}</p>}
    </Card>
  );
}

/** 這段期間賺多少、錢從哪裡來。三項加起來就是總共。 */
export function Breakdown({ report }: { report: PerformanceReport }) {
  const { t } = useT();
  const { summary, fx } = report, currency = foreign(report.currency);
  const other = fx?.status === 'ok' && fx.summary ? fx.summary : null;
  const parts = [['book', summary.unrealizedChange, 'ui.invest.perf.bookChange'], ['realized', summary.realizedPl, 'ui.invest.realized'], ['dividends', summary.dividends, 'ui.invest.perf.dividends']] as const;
  return (
    <Card aria-labelledby="breakdown-title" data-testid="breakdown">
      <CardHeader id="breakdown-title" title={t('ui.invest.perf.breakdown')} />
      <Gain value={num(summary.totalGain)} currency={currency} className="type-amount-large" />
      {other && <p className="type-body text-text2">{t('ui.invest.perf.about', { currency: fx!.baseCurrency })} <Money value={num(other.totalGain)} currency={foreign(fx!.baseCurrency)} sign="always" /></p>}
      {fx?.status === 'unavailable' && <p className="type-sub text-warn">{t('ui.invest.perf.noFx', { currency: fx.baseCurrency })}</p>}
      <dl className="mt-3 grid gap-1.5">
        {parts.map(([key, value, label]) => <PreviewLine key={key} label={t(label)}><Gain plain value={num(value)} currency={currency} className="text-text" /></PreviewLine>)}
      </dl>
      <p className="type-sub mt-2 text-text2">{t('ui.invest.perf.feesIncluded')} <Money value={num(summary.feesAndTaxes)} currency={currency} /></p>
      <dl className="mt-4 grid grid-cols-[repeat(auto-fit,minmax(min(8rem,100%),1fr))] gap-4 border-t border-line pt-4">
        <Fact label={t('ui.invest.perf.startValue')}><Money value={num(summary.startValue)} currency={currency} /></Fact>
        <Fact label={t('ui.invest.perf.putIn')}><Money value={num(summary.contributions)} currency={currency} /></Fact>
        <Fact label={t('ui.invest.perf.tookOut')}><Money value={num(summary.withdrawals)} currency={currency} /></Fact>
        <Fact label={t('ui.invest.perf.netFlow')}><Money value={num(summary.netFlow)} currency={currency} sign="always" /></Fact>
        <Fact label={t('ui.invest.perf.endValue')}><Money value={num(summary.endValue)} currency={currency} /></Fact>
      </dl>
    </Card>
  );
}

const FEW = 6, MANY = 200;
/** 放進去和拿出來的每一筆。新的在前。 */
export function Flows({ report, today, names }: { report: PerformanceReport; today: string; names: ReadonlyMap<string, string> }) {
  const { t } = useT();
  const [shown, setShown] = useState(FEW);
  const flows = useMemo(() => [...(report.flows ?? [])].reverse(), [report.flows]);
  return (
    <Card padded={false} aria-labelledby="flows-title" data-testid="flows">
      <CardHeader id="flows-title" title={<>{t('ui.invest.perf.flows')} <span className="type-body font-medium text-text2">{t('ui.invest.record.count', { count: flows.length.toLocaleString('zh-TW') })}</span></>} className="px-4 pt-4 pb-1" />
      {!flows.length ? <p className="type-body px-4 pb-5 text-text2">{t('ui.invest.perf.noFlows')}</p> : (
        <ul>
          {flows.slice(0, shown).map((flow, i) => (
            <li key={`${flow.date}${flow.stockId}${flow.kind}${i}`} className="[content-visibility:auto] [contain-intrinsic-block-size:auto_4rem]">
              <Row
                title={names.get(flow.stockId) ?? flow.symbol} detail={`${shortDay(flow.date, today)}・${t(flow.kind === 'buy' ? 'features.stocks.common.buy' : flow.kind === 'sell' ? 'features.stocks.common.sell' : 'ui.invest.record.dividend')}`}
                amount={<Money value={num(flow.amount)} currency={foreign(report.currency)} />} amountDetail={t(flow.direction === 'in' ? 'ui.invest.perf.in' : 'ui.invest.perf.out')}
              />
            </li>
          ))}
        </ul>
      )}
      {flows.length > FEW && (
        <button type="button" onClick={() => setShown(shown >= flows.length ? FEW : shown === FEW ? MANY : shown + MANY)} className="type-body min-h-12 w-full border-t border-line px-4 font-medium text-accent-text hover:bg-surface2/60 focus-visible:-outline-offset-2">
          {shown >= flows.length ? t('ui.invest.record.less') : shown === FEW && flows.length <= MANY ? t('ui.invest.record.all', { count: flows.length }) : t('ui.invest.perf.moreFlows')}
        </button>
      )}
    </Card>
  );
}
