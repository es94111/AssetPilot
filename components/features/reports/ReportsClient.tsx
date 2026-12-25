'use client';

import { Download, SlidersHorizontal } from 'lucide-react';
import Link from 'next/link';
import { useEffect, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { useShell } from '@/components/layout/ShellContext';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Segmented } from '@/components/ui/Segmented';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, isNetworkError } from '@/lib/clientApi';
import { REPORT_BASE_CURRENCY_DEFAULT } from '@/lib/reportCurrency';
import { useLedgerToday } from '../accounts/useLedgerToday';
import { Stale } from '../home/Notices';
import { Categories } from './Categories';
import { exportReport } from './exportCsv';
import { Hero } from './Hero';
import { defaultGrain, periodRange, recordedDays, type Period } from './model';
import { Moves } from './Moves';
import { Options, RateNote } from './Options';
import './reports.css';
import ReportsHeatmap, { type ReportsHeatmapMeta } from './ReportsHeatmap';
import { CustomRange, KindSwitch, PeriodPicker } from './Toolbar';
import { Trend } from './Trend';
import { useReport, type View } from './useReport';
import { useReportUrl } from './useReportUrl';
import { useReportWords } from './words';

/** 報表：一句話的答案、趨勢、分類、和上一段比。熱力圖是另一個分頁，自己讀資料，這時不讀報表。 */
export default function ReportsClient() {
  const { t } = useT();
  const show = useToast();
  const { timezone, canWrite, error: ledgerError, retry: retryLedgers } = useActiveLedger();
  const { params, setParams } = useReportUrl();
  const today = useLedgerToday(timezone, () => {}); // 換日時期間跟著變，會自己重讀
  const { tab, period, kind, currency } = params;
  const heatmap = tab === 'heatmap';
  const range = periodRange(period, today || '2026-01-01', params.from, params.to);
  const query = today && !heatmap ? { kind, currency, ...range } : null;
  const report = useReport(query);
  const [heatmapMeta, setHeatmapMeta] = useState<ReportsHeatmapMeta | null>(null);
  const [options, setOptions] = useState(false);
  const [exporting, setExporting] = useState(false);
  const words = useReportWords(currency, today || '2026-01-01');

  // 換條件時舊的內容先留著，連同它自己的期間一起，數字和標題才不會對不起來。
  const [shownPeriod, setShownPeriod] = useState<{ view: View; period: Period } | null>(null);
  useEffect(() => { if (report.view && !report.stale) setShownPeriod({ view: report.view, period }); }, [report.view, report.stale, period]);
  const view = report.failed ? null : report.view;
  const viewPeriod = report.stale && shownPeriod ? shownPeriod.period : period;
  const viewRange = view ? { from: view.query.from, to: view.query.to } : range;
  const grain = tab === 'trend' ? 'month' : tab === 'daily' ? 'day' : defaultGrain(viewRange, today || '2026-01-01');

  const meta = heatmap ? heatmapMeta : view && !report.stale ? { availableCurrencies: view.data.availableCurrencies, currency: view.data.currency } : null;
  const available = useKept(meta?.availableCurrencies);
  // 換期間後，每日或每月重新由期間決定。
  const setPeriod = (next: { period: Period; from?: string; to?: string }) => setParams({ from: '', to: '', tab: 'category', ...next });

  async function exportCsv() {
    if (!query) return;
    setExporting(true);
    try {
      await exportReport(query);
    } catch (error) {
      show(isNetworkError(error) ? t('ui.tx.noConnection') : (error as Error).message, 'error');
    }
    setExporting(false);
  }

  const noRate = report.failed && report.error instanceof ApiResponseError && report.error.code === 'RateUnavailable';
  return (
    <div className="rp-page">
      <PageHeader
        title={t('ui.shell.nav.analysis')}
        actions={(
          <>
            {!heatmap && <Button type="button" variant="outline" loading={exporting} disabled={!query} onClick={exportCsv}><Download strokeWidth={1.75} aria-hidden="true" className="rp-wide-only" />{t('features.reports.exportCsv')}</Button>}
            <Button type="button" variant="outline" aria-haspopup="dialog" onClick={() => setOptions(true)}><SlidersHorizontal strokeWidth={1.75} aria-hidden="true" className="rp-wide-only" />{t('ux.reportOptions')}</Button>
          </>
        )}
      />
      <div className="rp-bar">
        <Segmented label={t('ui.reports.view.label')} value={heatmap ? 'heatmap' : 'report'} onChange={(next) => setParams({ tab: next === 'heatmap' ? 'heatmap' : 'category' })} options={[{ value: 'report', label: t('ui.reports.view.report') }, { value: 'heatmap', label: t('ui.reports.view.heatmap') }]} />
        {!heatmap && <KindSwitch value={kind} onChange={(next) => setParams({ kind: next })} />}
        {!heatmap && today && <PeriodPicker period={period} range={range} today={today} name={words.when(period, range)} onChange={setPeriod} />}
        {/* 還不知道今天是哪一天時先留位置，下面的內容才不會往下跳。 */}
        {!heatmap && !today && !ledgerError && <div aria-hidden="true" className="rp-step min-h-12" />}
      </div>
      {!heatmap && today && period === 'custom' && <CustomRange range={range} onChange={(next) => setParams({ period: 'custom', ...next })} />}

      {!today && ledgerError ? <LoadErrorState error={ledgerError} onRetry={retryLedgers} /> : heatmap ? (
        today ? <ReportsHeatmap baseCurrency={currency} today={today} timezone={timezone} onMeta={setHeatmapMeta} /> : <Loading><Skeleton className="h-96 w-full rounded-card" /></Loading>
      ) : noRate ? (
        <Card role="alert"><EmptyState
          compact title={t('ui.reports.noRate.title', { currency })} hint={t(canWrite ? 'ui.reports.noRate.hint' : 'ui.reports.noRate.viewer')}
          action={(
            <>
              <Button type="button" variant="outline" onClick={() => setParams({ currency: REPORT_BASE_CURRENCY_DEFAULT })}>{t('ui.reports.noRate.useTwd')}</Button>
              {canWrite && <Link href="/finance/accounts" className={buttonVariants({ variant: 'outline' })}>{t('ui.reports.noRate.setRate')}</Link>}
            </>
          )}
        /></Card>
      ) : report.failed ? (
        <LoadErrorState error={report.error} onRetry={report.retry} />
      ) : (
        <div className="rp-body" data-stale={report.stale || undefined} aria-busy={report.stale || !view || undefined}>
          <Hero view={view} period={viewPeriod} today={today || '2026-01-01'} />
          {view && <RateNote rate={view.data.currency} timezone={timezone} />}
          {!!report.error && view && <Stale error={report.error} at={view.at} timezone={timezone} onRetry={report.retry} />}
          {view && recordedDays(view.data) === 0 ? <Nothing view={view} today={today} onLonger={() => setPeriod({ period: 'last6' })} /> : view ? (
            <div className="rp-grid">
              <div className="rp-trend"><Trend view={view} grain={grain} today={today} onGrain={(next) => setParams({ tab: next === 'day' ? 'daily' : 'trend' })} onLonger={() => setPeriod({ period: 'last6' })} /></div>
              <div className="rp-categories"><Categories key={kind} view={view} today={today} /></div>
              <div className="rp-moves"><Moves view={view} today={today} /></div>
            </div>
          ) : (
            <div className="rp-grid" aria-hidden="true">
              <div className="rp-trend"><Card><Skeleton className="h-6 w-28" /><Skeleton className="rp-wait-trend mt-4 w-full" /></Card></div>
              <div className="rp-categories"><Card><Skeleton className="h-6 w-28" /><Skeleton className="mt-4 h-3.5 w-full" />{Array.from({ length: 6 }, (_, i) => <Skeleton key={i} className="mt-4 h-10 w-full" />)}</Card></div>
            </div>
          )}
        </div>
      )}
      <Options open={options} onClose={() => setOptions(false)} currency={currency} available={available} rate={meta?.currency} timezone={timezone} onCurrency={(next) => { setOptions(false); setParams({ currency: next }); }} />
    </div>
  );
}

/** 這段期間什麼都沒有：不畫空的圖，直接給下一步。去年同期或上個月有紀錄時，差多少仍然有用。 */
function Nothing({ view, today, onLonger }: { view: View; today: string; onLonger: () => void }) {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
  const { quickAdd } = useShell();
  return (
    <>
      <Card>
        <EmptyState
          title={t(`ui.reports.none.${view.query.kind}`)} hint={t('ui.reports.noneHint')}
          action={(
            <>
              {canWrite && view.query.to >= today && <Button type="button" onClick={() => quickAdd({ type: view.query.kind })}>{t('ui.home.welcome.add')}</Button>}
              <Button type="button" variant="outline" onClick={onLonger}>{t('ui.reports.seeLonger')}</Button>
            </>
          )}
        />
      </Card>
      <Moves view={view} today={today} />
    </>
  );
}

/** 重新讀取時先沿用上一次的選項，選單才不會只剩一種幣別。 */
function useKept<T>(value: T | undefined) {
  const [kept, setKept] = useState(value);
  useEffect(() => { if (value) setKept(value); }, [value]);
  return value ?? kept;
}
