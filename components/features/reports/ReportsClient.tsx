'use client';

import { useState, useEffect, useCallback, useRef, useMemo } from 'react';
import Decimal from 'decimal.js';
import Link from 'next/link';
import Disclosure from '@/components/ui/Disclosure';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { apiGet, getActiveLedgerHeaders } from '@/lib/clientApi';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Input } from '@/components/ui/Input';
import { Select } from '@/components/ui/Select';
import ReportsHeatmap, { type ReportsHeatmapMeta } from '@/components/features/reports/ReportsHeatmap';
import Chart from 'chart.js/auto';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import type { DashboardCategoryNode } from '@/types/api';
import {
  REPORT_BASE_CURRENCY_DEFAULT,
  formatReportMoney,
  reportBaseCurrencyOptions,
  reportRateSourceLabelKey,
  resolveReportBaseCurrency,
} from '@/lib/reportCurrency';
import {
  KawaiiCalendarSakuraIcon,
  KawaiiCategoryIcon,
  KawaiiEmptyState,
  KawaiiExportTrayIcon,
  KawaiiGridBentoIcon,
  KawaiiReportPieIcon,
  KawaiiSparkleIcon,
  KawaiiTrendUpIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';

function money(n: number | string, currency: string, locale: string) {
  return formatReportMoney(n, currency, localeTag(locale));
}

function percentOf(total: number, value: number) {
  if (!total) return 0;
  return Math.max(4, Math.round((value / total) * 100));
}

function groupCategoryRows(rows: any[], uncategorized: string) {
  const groups = new Map<string, any>();
  rows.forEach((row, index) => {
    const parentName = row.parentName || row.name || uncategorized;
    const parentId = row.parentId || `parent-${parentName}-${index}`;
    if (!groups.has(parentId)) {
      groups.set(parentId, {
        parentId,
        parentName,
        parentColor: row.parentColor || row.color || '#94a3b8',
        totalDecimal: new Decimal(0),
        children: [],
      });
    }
    const group = groups.get(parentId);
    const amount = Number(row.total) || 0;
    group.totalDecimal = group.totalDecimal.plus(new Decimal(String(row.total ?? 0)));
    group.children.push({
      ...row,
      name: row.name || parentName,
      color: row.color || row.parentColor || '#94a3b8',
      total: amount,
    });
  });
  return Array.from(groups.values())
    .map(group => ({ ...group, total: group.totalDecimal.toNumber() }))
    .sort((a, b) => b.total - a.total);
}

function getDateRange(period: string, customFrom: string, customTo: string) {
  const now = new Date();
  let from = new Date(now.getFullYear(), now.getMonth(), 1);
  let to = new Date(now.getFullYear(), now.getMonth(), now.getDate());

  switch (period) {
    case 'lastMonth':
      from = new Date(now.getFullYear(), now.getMonth() - 1, 1);
      to = new Date(now.getFullYear(), now.getMonth(), 0);
      break;
    case 'last3':
      from = new Date(now.getFullYear(), now.getMonth() - 2, 1);
      break;
    case 'last6':
      from = new Date(now.getFullYear(), now.getMonth() - 5, 1);
      break;
    case 'thisYear':
      from = new Date(now.getFullYear(), 0, 1);
      break;
  }
  // Preserve calendar dates through the query string regardless of browser timezone.
  const formatDate = (date: Date) =>
    `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
  return {
    from: period === 'custom' && isCalendarIsoDate(customFrom) ? customFrom : formatDate(from),
    to: period === 'custom' && isCalendarIsoDate(customTo) ? customTo : formatDate(to),
  };
}

function shiftPeriod(from: string, to: string) {
  const start = new Date(from);
  const end = new Date(to);
  const span = end.getTime() - start.getTime();
  const previousEnd = new Date(start.getTime() - 24 * 60 * 60 * 1000);
  const previousStart = new Date(previousEnd.getTime() - span);
  return {
    from: previousStart.toISOString().split('T')[0],
    to: previousEnd.toISOString().split('T')[0],
  };
}

function compareText(current: number, previous: number, currency: string, locale: string, t: (path: string, vars?: Record<string, string | number>) => string) {
  const delta = current - previous;
  const sign = delta > 0 ? '+' : '';
  const formattedDelta = `${sign}${money(delta, currency, locale)}`;
  if (previous === 0) return t('features.reports.previousNoData', { delta: formattedDelta });
  const rate = Math.round((delta / previous) * 10000) / 100;
  return t('features.reports.compareWithRate', { delta: formattedDelta, rate: `${sign}${rate}` });
}

type ReportTab = 'category' | 'trend' | 'daily' | 'heatmap';

function normalizeReportTab(value: string | null): ReportTab {
  return value === 'trend' || value === 'daily' || value === 'heatmap' ? value : 'category';
}

function categoryRowKey(row: any) {
  return [
    row?.parentId || '',
    row?.categoryId || '',
    row?.name || '',
    row?.isOtherGroup ? 'other' : 'item',
  ].join('|');
}

export default function ReportsClient() {
  const { t, locale } = useT();
  // 熱力圖的「今天」以帳本時區為準，與伺服器彙總的日期一致，不受瀏覽器時區影響。
  const { timezone: userTimezone, error: ledgerError, retry: retryLedgers } = useActiveLedger();
  const router = useRouter();
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const currentQuery = searchParams.toString();
  const initialTab = searchParams.get('tab');
  const initialPeriod = searchParams.get('period');
  const initialType = searchParams.get('type');
  const [activeTab, setActiveTab] = useState<ReportTab>(normalizeReportTab(initialTab));
  const [period, setPeriod] = useState(initialPeriod || 'thisMonth');
  const [type, setType] = useState(initialType === 'income' ? 'income' : 'expense');
  const [customFrom, setCustomFrom] = useState(searchParams.get('from') || '');
  const [customTo, setCustomTo] = useState(searchParams.get('to') || '');
  const [baseCurrency, setBaseCurrency] = useState(resolveReportBaseCurrency(searchParams.get('baseCurrency')) || REPORT_BASE_CURRENCY_DEFAULT);
  const [reportData, setReportData] = useState<any>(null);
  const [previousReportData, setPreviousReportData] = useState<any>(null);
  const [loading, setLoading] = useState(true);
  const [exporting, setExporting] = useState(false);
  /** 報表讀取失敗的原因。背景更新失敗時沿用原本的數字，不設定。 */
  const [loadFailure, setLoadFailure] = useState<unknown>(null);
  const [exportError, setExportError] = useState('');
  const [selectedCategoryKey, setSelectedCategoryKey] = useState<string | null>(null);
  const [heatmapMeta, setHeatmapMeta] = useState<ReportsHeatmapMeta | null>(null);
  // 熱力圖分頁自己載入資料；這時不載入、也不輪詢看不到的分類／每日報表。
  const isHeatmap = activeTab === 'heatmap';
  const chartRef = useRef<HTMLCanvasElement>(null);
  const chartInstanceRef = useRef<Chart | null>(null);
  const reportRequestIdRef = useRef(0);
  // Chart data signature: skip rebuilds when data is unchanged during polling.
  const chartSignatureRef = useRef<string | null>(null);
  // Track the active theme so charts re-render with theme-matched axis/legend colors.
  const [isDarkTheme, setIsDarkTheme] = useState(false);

  useEffect(() => {
    const root = document.documentElement;
    const readTheme = () => setIsDarkTheme(root.classList.contains('dark-mode'));
    readTheme();
    const observer = new MutationObserver(readTheme);
    observer.observe(root, { attributes: true, attributeFilter: ['class'] });
    return () => observer.disconnect();
  }, []);

  const fetchReport = useCallback(async (opts: { silent?: boolean } = {}) => {
    const requestId = ++reportRequestIdRef.current;
    const { from, to } = getDateRange(period, customFrom, customTo);
    const previous = shiftPeriod(from, to);
    const currencyQuery = `&baseCurrency=${encodeURIComponent(baseCurrency)}`;
    if (!opts.silent) setLoading(true);
    try {
      const [currentData, previousData] = await Promise.all([
        apiGet(`/api/reports?type=${type}&from=${from}&to=${to}${currencyQuery}`),
        apiGet(`/api/reports?type=${type}&from=${previous.from}&to=${previous.to}${currencyQuery}`).catch(() => null),
      ]);
      if (requestId !== reportRequestIdRef.current) return;
      setReportData(currentData);
      setPreviousReportData(previousData);
      setLoadFailure(null);
    } catch (e) {
      if (requestId !== reportRequestIdRef.current) return;
      // 匯率不可用等情況會回 400；沿用既有靜默重試行為，但讓使用者看得到原因。
      if (!opts.silent) setLoadFailure(e);
      if (!opts.silent) { setReportData(null); setPreviousReportData(null); }
    } finally {
      if (requestId === reportRequestIdRef.current) setLoading(false);
    }
  }, [period, customFrom, customTo, type, baseCurrency]);

  useEffect(() => {
    if (!isHeatmap) void fetchReport();
  }, [fetchReport, isHeatmap]);

  // 進入熱力圖時丟掉分類／每日報表的資料，回來時重新載入，不會用新的幣別標示畫出舊數字。
  useEffect(() => {
    if (!isHeatmap) return;
    reportRequestIdRef.current += 1;
    setLoadFailure(null);
    setExportError('');
    setReportData(null);
    setPreviousReportData(null);
    // 回到其他分頁時先顯示載入中，直到重新載入完成。
    setLoading(true);
  }, [isHeatmap]);

  useEffect(() => {
    const nextTab = searchParams.get('tab');
    const nextPeriod = searchParams.get('period') || 'thisMonth';
    const nextType = searchParams.get('type') === 'income' ? 'income' : 'expense';
    const nextFrom = searchParams.get('from') || '';
    const nextTo = searchParams.get('to') || '';
    const nextBaseCurrency = resolveReportBaseCurrency(searchParams.get('baseCurrency')) || REPORT_BASE_CURRENCY_DEFAULT;
    const normalizedTab = normalizeReportTab(nextTab);
    if (normalizedTab !== activeTab) setActiveTab(normalizedTab);
    if (nextPeriod !== period) setPeriod(nextPeriod);
    if (nextType !== type) setType(nextType);
    if (nextFrom !== customFrom) setCustomFrom(nextFrom);
    if (nextTo !== customTo) setCustomTo(nextTo);
    if (nextBaseCurrency !== baseCurrency) setBaseCurrency(nextBaseCurrency);
  }, [currentQuery]);

  useEffect(() => {
    const params = new URLSearchParams();
    params.set('tab', activeTab);
    params.set('period', period);
    params.set('type', type);
    if (customFrom) params.set('from', customFrom);
    if (customTo) params.set('to', customTo);
    // 預設基準幣別不寫入 URL，維持既有連結與預設行為一致。
    if (baseCurrency !== REPORT_BASE_CURRENCY_DEFAULT) params.set('baseCurrency', baseCurrency);
    const nextQuery = params.toString();
    if (nextQuery !== currentQuery) {
      router.replace(`${pathname}?${nextQuery}`, { scroll: false });
    }
  }, [activeTab, period, type, customFrom, customTo, baseCurrency, currentQuery, pathname, router]);

  useEffect(() => {
    if (isHeatmap) return;
    function refreshVisibleReport() {
      if (document.visibilityState === 'visible') void fetchReport();
    }

    window.addEventListener('focus', refreshVisibleReport);
    document.addEventListener('visibilitychange', refreshVisibleReport);
    return () => {
      window.removeEventListener('focus', refreshVisibleReport);
      document.removeEventListener('visibilitychange', refreshVisibleReport);
    };
  }, [fetchReport, isHeatmap]);

  useEffect(() => {
    if (isHeatmap) return;
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') void fetchReport({ silent: true });
    }, 10000);
    return () => window.clearInterval(timer);
  }, [fetchReport, isHeatmap]);

  const catRows = useMemo(() => Array.isArray(reportData?.categoryBreakdown)
    ? reportData.categoryBreakdown.filter((row: any) => Number(row.total) > 0).sort((a: any, b: any) => Number(b.total) - Number(a.total))
    : [], [reportData]);

  const hasChartData = useMemo(() => {
    if (!reportData) return false;
    if (activeTab === 'category') return catRows.length > 0;
    const dataSet = activeTab === 'trend' ? (reportData?.monthlyMap || {}) : (reportData?.dailyMap || {});
    return Object.keys(dataSet).length > 0;
  }, [reportData, activeTab, catRows]);

  useEffect(() => {
    if (!reportData || !hasChartData || !chartRef.current) {
      if (chartInstanceRef.current) {
        chartInstanceRef.current.destroy();
        chartInstanceRef.current = null;
      }
      chartSignatureRef.current = null;
      return;
    }

    // Rebuild the chart only when the data signature actually changes.
    // This keeps silent polling from causing visible chart flicker.
    let signature: string;
    if (activeTab === 'category') {
      signature = 'category|' + type + '|' + catRows.map((r: any) => `${r.name}:${r.total}:${r.color}`).join(',');
    } else {
      const dataSet = activeTab === 'trend' ? (reportData?.monthlyMap || {}) : (reportData?.dailyMap || {});
      signature = activeTab + '|' + type + '|' + Object.keys(dataSet).sort().map((k) => `${k}:${dataSet[k]}`).join(',');
    }
    // Theme participates in the signature so switching light/dark rebuilds the chart.
    signature += '|theme:' + (isDarkTheme ? 'dark' : 'light');
    const sameCanvas = chartInstanceRef.current?.canvas === chartRef.current;
    if (chartInstanceRef.current && sameCanvas && chartSignatureRef.current === signature) return;

    if (chartInstanceRef.current) chartInstanceRef.current.destroy();

    const ctx = chartRef.current.getContext('2d');
    if (!ctx) return;

    // Theme-aware chrome resolved from CSS variables at render time.
    const styles = getComputedStyle(document.documentElement);
    const cssVar = (name: string, fallback: string) => (styles.getPropertyValue(name) || '').trim() || fallback;
    const textColor = cssVar('--text-secondary', isDarkTheme ? '#cbb9b5' : '#6b5659');
    const gridColor = isDarkTheme ? 'rgba(245, 235, 232, 0.09)' : 'rgba(56, 40, 43, 0.08)';
    const tooltipBg = isDarkTheme ? '#2d2428' : '#38282b';
    const tooltipText = '#fffcf8';
    const legendLabels = {
      color: textColor,
      usePointStyle: true,
      pointStyle: 'circle' as const,
      padding: 16,
      font: { size: 12 },
    };
    // Japanese Kawaii pastel-yet-high-contrast palette (sakura, matcha, honey, lavender-berry, sky).
    const colors = isDarkTheme
      ? ['#f09ab0', '#7dd3ae', '#eab86e', '#c8b6ff', '#82b4f8', '#ff9ebb', '#98dec0', '#f2949e', '#b5d68d', '#f5b895']
      : ['#bd3f60', '#1f6f54', '#c97a2b', '#7b5ea7', '#3d7ab5', '#d96b86', '#4a9b7f', '#b56576', '#6d8a4e', '#e08e6d'];
    let chartConfig: any = { type: 'bar', data: { datasets: [] }, options: { responsive: true } };

    if (activeTab === 'category') {
      const filtered = catRows;
      chartConfig = {
        type: 'pie',
        data: {
          labels: filtered.map((row: any) => row.name || t('features.common.uncategorized')),
          datasets: [{
            data: filtered.map((row: any) => Number(row.total) || 0),
            backgroundColor: filtered.map((row: any, index: number) => row.color || colors[index % colors.length]),
            borderColor: isDarkTheme ? '#231c1f' : '#fffcf8',
            borderWidth: 2,
            hoverOffset: 6,
          }],
        },
        options: {
          responsive: true,
          plugins: {
            legend: { position: 'bottom', labels: legendLabels },
            tooltip: {
              backgroundColor: tooltipBg,
              titleColor: tooltipText,
              bodyColor: tooltipText,
              padding: 10,
              cornerRadius: 10,
            },
          },
          onClick: (_event: any, elements: any[]) => {
            if (!elements.length) return;
            const row = filtered[elements[0].index];
            setSelectedCategoryKey(row ? categoryRowKey(row) : null);
          },
        },
      };
    } else {
      const dataSet = activeTab === 'trend' ? (reportData?.monthlyMap || {}) : (reportData?.dailyMap || {});
      const sortedKeys = Object.keys(dataSet).sort();
      chartConfig = {
        type: 'bar',
        data: {
          labels: sortedKeys,
          datasets: [{
            label: type === 'expense' ? t('features.common.expense') : t('features.common.income'),
            data: sortedKeys.map((key) => Number(dataSet[key]) || 0),
            backgroundColor: type === 'expense'
              ? (isDarkTheme ? 'rgba(242, 148, 158, 0.85)' : 'rgba(189, 59, 75, 0.82)')
              : (isDarkTheme ? 'rgba(125, 211, 174, 0.85)' : 'rgba(31, 111, 84, 0.82)'),
            borderRadius: 8,
            maxBarThickness: 48,
          }],
        },
        options: {
          responsive: true,
          plugins: {
            legend: { position: 'bottom', labels: legendLabels },
            tooltip: {
              backgroundColor: tooltipBg,
              titleColor: tooltipText,
              bodyColor: tooltipText,
              padding: 10,
              cornerRadius: 10,
            },
          },
          scales: {
            x: {
              ticks: { color: textColor, font: { size: 11 } },
              grid: { display: false },
              border: { color: gridColor },
            },
            y: {
              beginAtZero: true,
              ticks: { color: textColor, font: { size: 11 } },
              grid: { color: gridColor, drawTicks: false },
              border: { display: false },
            },
          },
        },
      };
    }

    chartInstanceRef.current = new Chart(ctx, chartConfig);
    chartSignatureRef.current = signature;
  }, [reportData, hasChartData, activeTab, type, catRows, t, isDarkTheme]);

  // Destroy the chart only on unmount so data refreshes can reuse it.
  useEffect(() => () => {
    chartInstanceRef.current?.destroy();
    chartInstanceRef.current = null;
  }, []);

  const grandTotal = reportData?.total || catRows.reduce((sum: number, row: any) => sum + Number(row.total), 0);
  const previousTotal = previousReportData?.total || 0;
  const selectedRow = selectedCategoryKey ? catRows.find((row: any) => categoryRowKey(row) === selectedCategoryKey) : null;
  const expenseGroups = useMemo(() => groupCategoryRows(catRows, t('features.common.uncategorized')), [catRows, t]);

  const currencyMeta = isHeatmap ? heatmapMeta : reportData;
  const rateInfo = (currencyMeta?.currency as any) || null;
  const baseCurrencyOptions = useMemo(
    () => reportBaseCurrencyOptions(currencyMeta?.availableCurrencies, baseCurrency),
    [currencyMeta, baseCurrency],
  );
  const rateSourceText = useMemo(() => {
    const key = reportRateSourceLabelKey(rateInfo?.source);
    return key ? t(key) : String(rateInfo?.source || '');
  }, [rateInfo, t]);
  const rateTimeText = useMemo(() => {
    const value = rateInfo?.fetchedAt;
    if (!value) return t('features.reports.rateTimestampUnavailable');
    const parsed = new Date(value);
    if (Number.isNaN(parsed.getTime())) return String(value);
    try {
      return parsed.toLocaleString(localeTag(locale));
    } catch {
      return parsed.toISOString();
    }
  }, [rateInfo, locale, t]);

  async function exportCsv() {
    const { from, to } = getDateRange(period, customFrom, customTo);
    const params = new URLSearchParams({ type, from, to, baseCurrency });
    setExporting(true);
    setExportError('');
    try {
      const res = await fetch(`/api/reports/export?${params.toString()}`, {
        credentials: 'include',
        headers: getActiveLedgerHeaders(),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        throw new Error(data.error || `HTTP ${res.status}`);
      }
      const blob = await res.blob();
      const href = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = href;
      a.download = (res.headers.get('Content-Disposition') || '').match(/filename="([^"]+)"/)?.[1] || 'reports.csv';
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(href);
    } catch (e: any) {
      setExportError(String(e?.message || e));
    }
    setExporting(false);
  }

  function transactionsHref(row: DashboardCategoryNode) {
    const { from, to } = getDateRange(period, customFrom, customTo);
    const params = new URLSearchParams({
      type,
      dateFrom: from,
      dateTo: to,
      categoryId: row.categoryId || row.parentId,
      includedInStats: '1',
    });
    if (row.isOtherGroup && row.parentId !== '__uncategorized__') params.set('categoryMatch', 'exact');
    if (type === 'expense') params.set('categorySource', 'report');
    return `/finance/transactions?${params.toString()}`;
  }

  const reportTabs = [
    { id: 'category' as const, Icon: KawaiiReportPieIcon },
    { id: 'trend' as const, Icon: KawaiiTrendUpIcon },
    { id: 'daily' as const, Icon: KawaiiCalendarSakuraIcon },
    { id: 'heatmap' as const, Icon: KawaiiGridBentoIcon },
  ];

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <KawaiiReportPieIcon size={24} aria-hidden="true" />
        </span>
        <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">{t('features.reports.title')}</h2>
      </div>
      <div
        role="group"
        aria-label={t("features.reports.title")}
        className="inline-flex flex-wrap gap-1.5 rounded-2xl border border-[var(--border)] bg-[var(--surface-subtle)] p-1.5"
      >
        {reportTabs.map(({ id: tab, Icon }) => {
          const active = activeTab === tab;
          return (
            <button
              key={tab}
              type="button"
              aria-pressed={active}
              className={`inline-flex min-h-11 items-center gap-1.5 rounded-xl px-4 py-2 text-sm transition-colors duration-150 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[var(--focus-ring)] ${
                active
                  ? 'border border-[color-mix(in_srgb,var(--primary)_24%,transparent)] bg-[var(--surface)] font-semibold text-[var(--primary-solid)] shadow-sm dark:text-[var(--primary)]'
                  : 'border border-transparent font-medium text-[var(--text-secondary)] hover:bg-[var(--surface-hover)] hover:text-[var(--text)]'
              }`}
              onClick={() => setActiveTab(tab)}
            >
              <Icon size={16} className="shrink-0" aria-hidden="true" />
              <span>{t(`features.reports.tabs.${tab}`)}</span>
            </button>
          );
        })}
      </div>

      {!isHeatmap && (
      <div className="flex flex-wrap items-start gap-3">
        <Select options={[
          { label: t('features.reports.periods.thisMonth'), value: 'thisMonth' },
          { label: t('features.reports.periods.lastMonth'), value: 'lastMonth' },
          { label: t('features.reports.periods.last3'), value: 'last3' },
          { label: t('features.reports.periods.last6'), value: 'last6' },
          { label: t('features.reports.periods.thisYear'), value: 'thisYear' },
          { label: t('features.reports.periods.custom'), value: 'custom' },
        ]} value={period} onChange={(e) => setPeriod(e.target.value)} label={t('features.reports.periodLabel')} className="w-40" />
        {period === 'custom' && (
          <>
            <Input type="date" value={customFrom} onChange={(e) => setCustomFrom(e.target.value)} label={t('features.reports.start')} />
            <Input type="date" value={customTo} onChange={(e) => setCustomTo(e.target.value)} label={t('features.reports.end')} />
          </>
        )}
        <Select options={[{ label: t('features.common.expense'), value: 'expense' }, { label: t('features.common.income'), value: 'income' }]} value={type} onChange={(e) => setType(e.target.value)} label={t('features.common.type')} className="w-32" />
      </div>
      )}

      <Disclosure title={t('ux.reportOptions')} className="max-w-xl">
        <div className="flex flex-wrap items-end gap-3">
        <Select
          options={baseCurrencyOptions.map((code) => ({ label: code, value: code }))}
          value={baseCurrency}
          onChange={(e) => setBaseCurrency(e.target.value)}
          label={t('features.reports.baseCurrencyLabel')}
          className="w-32"
        />
        {!isHeatmap && (
        <div className="flex items-end pb-1">
          <button
            type="button"
            className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-[var(--border)] bg-[var(--surface)] px-4 py-2 text-sm font-medium text-[var(--text)] transition-colors duration-150 hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[var(--focus-ring)]"
            onClick={exportCsv}
            disabled={exporting}
          >
            <KawaiiExportTrayIcon size={16} aria-hidden="true" />
            <span>{exporting ? t('features.reports.exporting') : t('features.reports.exportCsv')}</span>
          </button>
        </div>
        )}
        </div>
      </Disclosure>

      {rateInfo && baseCurrency !== REPORT_BASE_CURRENCY_DEFAULT && (
        <p className="text-xs text-[var(--text-muted)]">
          {t('features.reports.rateSource', { source: rateSourceText, time: rateTimeText })}
        </p>
      )}
      {exportError && !isHeatmap && (
        <p role="alert" className="text-sm text-[var(--expense)]">{exportError}</p>
      )}

      {isHeatmap ? (
        userTimezone
          ? <ReportsHeatmap baseCurrency={baseCurrency} userTimezone={userTimezone} onMeta={setHeatmapMeta} />
          : ledgerError
            ? <LoadErrorState error={ledgerError} onRetry={retryLedgers} />
            : <div className="ui-skeleton h-96 w-full rounded-2xl" role="status" aria-busy="true" aria-label={t('common.loading')} />
      ) : loadFailure && !loading ? (
        <LoadErrorState error={loadFailure} onRetry={() => void fetchReport()} />
      ) : (
      <>
      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
        <div className="kawaii-sticker flex items-center gap-4 p-4">
          <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)]">
            <KawaiiWalletIcon size={22} aria-hidden="true" />
          </span>
          <div className="min-w-0">
            <p className="text-sm text-[var(--text-secondary)]">{t('features.reports.currentTotal')}</p>
            <p className="text-2xl font-bold tabular-nums text-[var(--text)]">{reportData ? money(grandTotal, baseCurrency, locale) : '…'}</p>
          </div>
        </div>
        <div className="kawaii-sticker flex items-center gap-4 p-4">
          <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl ${(grandTotal - previousTotal) >= 0 ? 'bg-[var(--income-bg)] text-[var(--income)]' : 'bg-[var(--expense-bg)] text-[var(--expense)]'}`}>
            <KawaiiSparkleIcon size={22} aria-hidden="true" />
          </span>
          <div className="min-w-0">
            <p className="text-sm text-[var(--text-secondary)]">{t('features.reports.comparedPrevious')}</p>
            <p className={`text-xl font-bold tabular-nums ${grandTotal === previousTotal ? 'text-[var(--text)]' : (grandTotal > previousTotal) === (type === 'income') ? 'text-[var(--income)]' : 'text-[var(--expense)]'}`}>{reportData ? compareText(grandTotal, previousTotal, baseCurrency, locale, t) : '…'}</p>
          </div>
        </div>
      </div>

      {loading ? (
        <div className="kawaii-sticker p-6 space-y-3" aria-busy="true">
          <div className="ui-skeleton h-64 w-full" />
        </div>
      ) : !hasChartData ? (
        <div className="empty-state kawaii-stitch">
          <KawaiiEmptyState variant="cat" size={112} aria-hidden="true" />
          <p className="empty-state-title">{t('common.noData')}</p>
          <p className="empty-state-hint">{t(`features.reports.tabs.${activeTab}`)}</p>
        </div>
      ) : (
        <div className="kawaii-sticker p-6">
          <canvas ref={chartRef} className="max-h-96" />
        </div>
      )}
      </>
      )}

      {!loading && activeTab === 'category' && catRows.length > 0 && (
        <div className="kawaii-sticker p-6 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--border)] pb-3">
            <h3 className="flex items-center gap-2 font-semibold text-lg text-[var(--text)]">
              <KawaiiReportPieIcon size={19} className="text-[var(--primary)]" aria-hidden="true" />
              {t('features.reports.detailTitle', { type: type === 'expense' ? t('features.common.expense') : t('features.common.income') })}
            </h3>
            <p className="font-bold tabular-nums text-[var(--text)]">{t('features.reports.total', { amount: money(grandTotal, baseCurrency, locale) })}</p>
          </div>
          {selectedRow && (
            <div className="rounded-xl border border-[color-mix(in_srgb,var(--primary)_24%,var(--border))] bg-[var(--primary-light-bg)] px-4 py-3 text-sm text-[var(--text)]">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <span>{t('features.reports.selectedCategory')}<strong>{selectedRow.parentName && selectedRow.parentName !== selectedRow.name ? `${selectedRow.parentName} › ` : ''}{selectedRow.name}</strong>{t('features.reports.selectedCategoryAmount', { amount: money(selectedRow.total, baseCurrency, locale) })}</span>
                <Link href={transactionsHref(selectedRow)} className="inline-flex min-h-11 items-center rounded-md px-3 font-semibold text-[var(--primary-solid)] underline underline-offset-4 dark:text-[var(--primary)]">
                  {t('features.reports.viewTransactions')}
                </Link>
              </div>
            </div>
          )}
          {type === 'expense' ? expenseGroups.map((group: any) => {
            const percentage = grandTotal > 0 ? Math.round((Number(group.total) / grandTotal) * 100) : 0;
            return (
              <div key={group.parentId} className="rounded-xl px-2 py-2 text-sm">
                <div className="flex items-center gap-3">
                  <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-lg bg-[var(--surface-subtle)]">
                    <KawaiiCategoryIcon category={group.parentName} type={type} size={16} aria-hidden="true" />
                  </span>
                  <span className="w-2.5 h-2.5 shrink-0 rounded-full" style={{ background: group.parentColor }} />
                  <span className="flex-1 text-left font-medium text-[var(--text)]">{group.parentName}</span>
                  <div className="hidden w-32 h-2 sm:block bg-[var(--surface-subtle)] rounded-full overflow-hidden">
                    <div className="h-full rounded-full flex overflow-hidden" style={{ width: `${percentOf(grandTotal, group.total)}%`, background: group.parentColor }}>
                      {group.children.map((child: any, childIndex: number) => {
                        const width = group.total > 0 ? (Number(child.total) / group.total) * 100 : 0;
                        return (
                          <div
                            key={`${group.parentId}-${child.name}-bar-${childIndex}`}
                            title={`${child.name} ${money(child.total, baseCurrency, locale)}`}
                            style={{ width: `${width}%`, background: child.color || '#94a3b8', height: '100%' }}
                          />
                        );
                      })}
                    </div>
                  </div>
                  <span className="w-12 text-right tabular-nums text-[var(--text-secondary)]">{percentage}%</span>
                  <span className="w-24 text-right font-semibold tabular-nums text-[var(--text)]">{money(group.total, baseCurrency, locale)}</span>
                </div>
                <div className="mt-2 flex flex-wrap gap-x-3 gap-y-1 pl-10 text-xs text-[var(--text-secondary)]">
                  {group.children.map((child: any, childIndex: number) => {
                    const selected = selectedCategoryKey === categoryRowKey(child);
                    return (
                      <div key={`${group.parentId}-${child.name}-${childIndex}`} className={`flex flex-wrap items-center gap-x-2 rounded-lg px-2 text-sm ${selected ? 'bg-[var(--primary-light-bg)]' : ''}`}>
                        <span className="flex min-w-0 items-center gap-1.5">
                          <span aria-hidden="true" className="h-2 w-2 shrink-0 rounded-full" style={{ background: child.color || '#94a3b8' }} />
                          {child.name}
                        </span>
                        <Link href={transactionsHref(child)}
                          aria-label={`${t('features.reports.viewTransactions')} · ${group.parentName} › ${child.name}`}
                          className="inline-flex min-h-11 items-center text-[var(--primary-solid)] underline underline-offset-4 dark:text-[var(--primary)]">
                          {t('features.reports.viewTransactions')}
                        </Link>
                      </div>
                    );
                  })}
                </div>
              </div>
            );
          }) : catRows.map((row: any, index: number) => {
            const percentage = grandTotal > 0 ? Math.round((Number(row.total) / grandTotal) * 100) : 0;
            const selected = selectedCategoryKey === categoryRowKey(row);
            return (
              <div key={`${row.parentId}-${index}`} className={`flex flex-wrap items-center gap-3 rounded-xl px-2 py-1 text-sm ${selected ? 'bg-[var(--primary-light-bg)]' : ''}`}>
                <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-lg bg-[var(--surface-subtle)]">
                  <KawaiiCategoryIcon category={row.name || row.parentName} type={type} size={16} aria-hidden="true" />
                </span>
                <span className="w-2.5 h-2.5 shrink-0 rounded-full" style={{ background: row.color || '#94a3b8' }} />
                <span className="flex-1 text-left text-[var(--text)]">{row.parentName && row.parentName !== row.name ? `${row.parentName} › ` : ''}{row.name || t('features.common.uncategorized')}</span>
                <div className="hidden w-32 h-2 sm:block bg-[var(--surface-subtle)] rounded-full overflow-hidden">
                  <div className="h-full rounded-full" style={{ width: `${percentage}%`, background: row.color || '#94a3b8' }} />
                </div>
                <span className="w-12 text-right tabular-nums text-[var(--text-secondary)]">{percentage}%</span>
                <span className="shrink-0 text-end font-semibold tabular-nums text-[var(--text)]">{money(row.total, baseCurrency, locale)}</span>
                <Link href={transactionsHref(row)}
                  aria-label={`${t('features.reports.viewTransactions')} · ${row.parentName && row.parentName !== row.name ? `${row.parentName} › ` : ''}${row.name}`}
                  className="inline-flex min-h-11 items-center text-[var(--primary-solid)] underline underline-offset-4 dark:text-[var(--primary)]">
                  {t('features.reports.viewTransactions')}
                </Link>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}
