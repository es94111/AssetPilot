'use client';

import { useCallback, useEffect, useId, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { apiGet } from '@/lib/clientApi';
import { Select } from '@/components/ui/Select';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { formatReportMoney } from '@/lib/reportCurrency';
import {
  addDays,
  buildHeatmap,
  calendarYearRange,
  rollingYearRange,
  type HeatmapCell,
  type HeatmapLevel,
  type HeatmapModel,
} from '@/lib/reportHeatmap';
import { KawaiiExpenseBerryIcon, KawaiiIncomeLeafIcon } from '@/components/icons/KawaiiIcons';

type HeatmapType = 'expense' | 'income';

const CELL = 11;
const GAP = 3;
const STEP = CELL + GAP;
const LEFT_GUTTER = 30;
const TOP_GUTTER = 18;
const RIGHT_PADDING = 18;
const YEAR_OPTION_COUNT = 5;
// 深淺比例：顏色以主題的收入／支出色和底色混合，淺色與深色主題都會跟著 CSS 變數切換。
const LEVEL_MIX: Record<Exclude<HeatmapLevel, 0>, number> = { 1: 28, 2: 50, 3: 74, 4: 100 };

function todayLocalIso() {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
}

function levelFill(type: HeatmapType, level: HeatmapLevel) {
  if (level === 0) return 'var(--surface-subtle)';
  const color = type === 'expense' ? 'var(--expense)' : 'var(--income)';
  const mix = LEVEL_MIX[level];
  return mix === 100 ? color : `color-mix(in srgb, ${color} ${mix}%, var(--surface-subtle))`;
}

function transactionsHref(type: HeatmapType, date: string) {
  const params = new URLSearchParams({ type, dateFrom: date, dateTo: date, includedInStats: '1' });
  return `/finance/transactions?${params.toString()}`;
}

function resolveRange(rangeKey: string, today: string) {
  if (rangeKey !== 'rolling' && /^\d{4}$/u.test(rangeKey)) {
    const range = calendarYearRange(Number(rangeKey));
    // 今年只算到今天，未來日期不會有實際收支。
    return range.to > today ? { from: range.from, to: today } : range;
  }
  return rollingYearRange(today);
}

interface HeatmapCardProps {
  type: HeatmapType;
  model: HeatmapModel;
  currency: string;
}

export function HeatmapCard({ type, model, currency }: HeatmapCardProps) {
  const { t, locale } = useT();
  const router = useRouter();
  const tag = localeTag(locale);
  const hintId = useId();
  const scrollRef = useRef<HTMLDivElement>(null);
  const containerRef = useRef<HTMLDivElement>(null);
  const cellRefs = useRef(new Map<string, SVGRectElement>());
  const [active, setActive] = useState<{ cell: HeatmapCell; x: number; y: number } | null>(null);
  const [keyboardDate, setKeyboardDate] = useState<string | null>(null);

  const money = useCallback((amount: number) => formatReportMoney(amount, currency, tag), [currency, tag]);
  const dateFormatter = useMemo(
    () => new Intl.DateTimeFormat(tag, { year: 'numeric', month: 'short', day: 'numeric', weekday: 'short', timeZone: 'UTC' }),
    [tag],
  );
  const monthFormatter = useMemo(() => new Intl.DateTimeFormat(tag, { month: 'short', timeZone: 'UTC' }), [tag]);
  const weekdayFormatter = useMemo(() => new Intl.DateTimeFormat(tag, { weekday: 'short', timeZone: 'UTC' }), [tag]);
  const formatDate = useCallback((date: string) => dateFormatter.format(new Date(`${date}T00:00:00Z`)), [dateFormatter]);

  const cellsByDate = useMemo(() => {
    const map = new Map<string, HeatmapCell>();
    for (const week of model.weeks) for (const cell of week) if (cell.inRange) map.set(cell.date, cell);
    return map;
  }, [model]);

  const cellLabel = useCallback(
    (cell: HeatmapCell) => t('features.reports.heatmap.cellLabel', {
      date: formatDate(cell.date),
      amount: cell.amount > 0 ? money(cell.amount) : t('features.reports.heatmap.noRecord'),
    }),
    [t, formatDate, money],
  );

  const width = LEFT_GUTTER + model.weeks.length * STEP + RIGHT_PADDING;
  const height = TOP_GUTTER + 7 * STEP;
  const title = type === 'expense' ? t('features.reports.heatmap.expenseTitle') : t('features.reports.heatmap.incomeTitle');
  const Icon = type === 'expense' ? KawaiiExpenseBerryIcon : KawaiiIncomeLeafIcon;

  // 最新的日期在右側；窄螢幕預設捲到最右邊，和 GitHub 一樣先看到最近的紀錄。
  useEffect(() => {
    const node = scrollRef.current;
    if (node) node.scrollLeft = node.scrollWidth;
  }, [model.from, model.to]);

  const showCell = useCallback((cell: HeatmapCell) => {
    const rect = cellRefs.current.get(cell.date);
    const container = containerRef.current;
    if (!rect || !container) return;
    const cellBox = rect.getBoundingClientRect();
    const box = container.getBoundingClientRect();
    const center = cellBox.left - box.left + cellBox.width / 2;
    // 讓提示框不要超出卡片左右邊界。
    const edge = Math.min(110, box.width / 2);
    setActive({ cell, x: Math.min(Math.max(center, edge), box.width - edge), y: cellBox.top - box.top });
  }, []);

  function openDay(cell: HeatmapCell) {
    if (cell.amount > 0) router.push(transactionsHref(type, cell.date));
  }

  function onKeyDown(event: React.KeyboardEvent<HTMLDivElement>) {
    const current = keyboardDate && cellsByDate.has(keyboardDate) ? keyboardDate : (model.maxDate || model.to);
    const moves: Record<string, number> = { ArrowLeft: -7, ArrowRight: 7, ArrowUp: -1, ArrowDown: 1 };
    let next: string | null = null;
    if (event.key in moves) next = addDays(current, moves[event.key]);
    else if (event.key === 'Home') next = model.from;
    else if (event.key === 'End') next = model.to;
    else if (event.key === 'Enter' || event.key === ' ') {
      const cell = cellsByDate.get(current);
      if (cell) {
        event.preventDefault();
        openDay(cell);
      }
      return;
    } else {
      return;
    }
    event.preventDefault();
    const cell = next ? cellsByDate.get(next) : undefined;
    if (!cell) return;
    setKeyboardDate(cell.date);
    showCell(cell);
    cellRefs.current.get(cell.date)?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' });
  }

  function onFocus() {
    const date = keyboardDate && cellsByDate.has(keyboardDate) ? keyboardDate : (model.maxDate || model.to);
    const cell = cellsByDate.get(date);
    if (!cell) return;
    setKeyboardDate(cell.date);
    showCell(cell);
  }

  const legendLevels: HeatmapLevel[] = [0, 1, 2, 3, 4];
  const legendTitle = (level: HeatmapLevel) => {
    if (level === 0) return t('features.reports.heatmap.noRecord');
    const range = model.levelRanges.find((item) => item.level === level);
    if (!range) return '';
    return range.min === range.max ? money(range.min) : `${money(range.min)} – ${money(range.max)}`;
  };

  return (
    <section className="kawaii-sticker space-y-4 p-5 sm:p-6" aria-label={title}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <h3 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
          <span className={`flex h-8 w-8 items-center justify-center rounded-xl ${type === 'expense' ? 'bg-[var(--expense-bg)] text-[var(--expense)]' : 'bg-[var(--income-bg)] text-[var(--income)]'}`}>
            <Icon size={17} aria-hidden="true" />
          </span>
          {title}
        </h3>
        <div className="text-end text-sm text-[var(--text-secondary)]">
          <p className="tabular-nums">{t('features.reports.heatmap.summary', { days: model.activeDays, total: money(model.total) })}</p>
          {model.maxDate && (
            <p className="tabular-nums">{t('features.reports.heatmap.maxDay', { amount: money(model.maxAmount), date: formatDate(model.maxDate) })}</p>
          )}
        </div>
      </div>

      <div ref={containerRef} className="relative">
        <div
          ref={scrollRef}
          role="group"
          tabIndex={0}
          aria-label={t('features.reports.heatmap.chartLabel', { title, from: formatDate(model.from), to: formatDate(model.to) })}
          aria-describedby={hintId}
          onKeyDown={onKeyDown}
          onFocus={onFocus}
          onBlur={() => setActive(null)}
          className="overflow-x-auto rounded-xl pb-1 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[var(--focus-ring)]"
        >
          <svg
            viewBox={`0 0 ${width} ${height}`}
            width="100%"
            style={{ minWidth: width, maxWidth: width * 1.45 }}
            className="block h-auto"
            aria-hidden="true"
            onMouseLeave={() => setActive(null)}
          >
            {model.monthLabels.map((label) => (
              <text
                key={`${label.year}-${label.month}`}
                x={LEFT_GUTTER + label.weekIndex * STEP}
                y={11}
                fontSize={10}
                fill="var(--text-secondary)"
              >
                {monthFormatter.format(new Date(Date.UTC(label.year, label.month - 1, 1)))}
              </text>
            ))}
            {[1, 3, 5].map((weekday) => (
              <text
                key={weekday}
                x={0}
                y={TOP_GUTTER + weekday * STEP + CELL - 2}
                fontSize={9}
                fill="var(--text-secondary)"
              >
                {/* 2024-01-07 是週日，依序取得各語系的星期縮寫。 */}
                {weekdayFormatter.format(new Date(Date.UTC(2024, 0, 7 + weekday)))}
              </text>
            ))}
            {model.weeks.map((week, weekIndex) => week.map((cell) => {
              if (!cell.inRange) return null;
              const selected = active?.cell.date === cell.date;
              return (
                <rect
                  key={cell.date}
                  ref={(node) => {
                    if (node) cellRefs.current.set(cell.date, node);
                    else cellRefs.current.delete(cell.date);
                  }}
                  x={LEFT_GUTTER + weekIndex * STEP}
                  y={TOP_GUTTER + cell.weekday * STEP}
                  width={CELL}
                  height={CELL}
                  rx={2.5}
                  fill={levelFill(type, cell.level)}
                  stroke={selected ? 'var(--text)' : cell.level === 0 ? 'color-mix(in srgb, var(--border) 80%, transparent)' : 'none'}
                  strokeWidth={selected ? 1.5 : 1}
                  style={{ cursor: cell.amount > 0 ? 'pointer' : 'default' }}
                  onMouseEnter={() => showCell(cell)}
                  onClick={() => openDay(cell)}
                />
              );
            }))}
          </svg>
        </div>

        {active && (
          <div
            role="presentation"
            className="pointer-events-none absolute z-10 -translate-x-1/2 -translate-y-full whitespace-nowrap rounded-lg bg-[#38282b] px-2.5 py-1.5 text-xs font-medium text-[#fffcf8] shadow-md tabular-nums dark:bg-[#2d2428]"
            style={{ left: active.x, top: active.y - 6 }}
          >
            {cellLabel(active.cell)}
          </div>
        )}
        <span className="sr-only" aria-live="polite">{active && keyboardDate === active.cell.date ? cellLabel(active.cell) : ''}</span>
      </div>

      <div className="flex flex-wrap items-center justify-between gap-3 text-xs text-[var(--text-secondary)]">
        <p id={hintId}>{t('features.reports.heatmap.hint')}</p>
        <div className="flex items-center gap-1.5" aria-hidden="true">
          <span>{t('features.reports.heatmap.less')}</span>
          {legendLevels.map((level) => (
            <span
              key={level}
              title={legendTitle(level)}
              className="inline-block h-[11px] w-[11px] rounded-[2.5px]"
              style={{
                background: levelFill(type, level),
                boxShadow: level === 0 ? 'inset 0 0 0 1px color-mix(in srgb, var(--border) 80%, transparent)' : undefined,
              }}
            />
          ))}
          <span>{t('features.reports.heatmap.more')}</span>
        </div>
      </div>
    </section>
  );
}

export default function ReportsHeatmap({ baseCurrency }: { baseCurrency: string }) {
  const { t } = useT();
  const today = todayLocalIso();
  const currentYear = Number(today.slice(0, 4));
  const [rangeKey, setRangeKey] = useState('rolling');
  const [data, setData] = useState<{ expense: Record<string, number>; income: Record<string, number> } | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const requestIdRef = useRef(0);
  const range = useMemo(() => resolveRange(rangeKey, today), [rangeKey, today]);

  const load = useCallback(async (opts: { silent?: boolean } = {}) => {
    const requestId = ++requestIdRef.current;
    const query = `from=${range.from}&to=${range.to}&baseCurrency=${encodeURIComponent(baseCurrency)}`;
    if (!opts.silent) setLoading(true);
    try {
      const [expense, income] = await Promise.all([
        apiGet(`/api/reports?type=expense&${query}`),
        apiGet(`/api/reports?type=income&${query}`),
      ]);
      if (requestId !== requestIdRef.current) return;
      setData({ expense: expense?.dailyMap || {}, income: income?.dailyMap || {} });
      setError('');
    } catch (e: any) {
      if (requestId !== requestIdRef.current) return;
      if (!opts.silent) {
        setError(String(e?.message || ''));
        setData(null);
      }
    } finally {
      if (requestId === requestIdRef.current) setLoading(false);
    }
  }, [range.from, range.to, baseCurrency]);

  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    function refreshVisible() {
      if (document.visibilityState === 'visible') void load({ silent: true });
    }
    window.addEventListener('focus', refreshVisible);
    document.addEventListener('visibilitychange', refreshVisible);
    return () => {
      window.removeEventListener('focus', refreshVisible);
      document.removeEventListener('visibilitychange', refreshVisible);
    };
  }, [load]);

  const models = useMemo(() => data && {
    expense: buildHeatmap(data.expense, range.from, range.to),
    income: buildHeatmap(data.income, range.from, range.to),
  }, [data, range.from, range.to]);

  const rangeOptions = [
    { label: t('features.reports.heatmap.rollingYear'), value: 'rolling' },
    ...Array.from({ length: YEAR_OPTION_COUNT }, (_, index) => {
      const year = currentYear - index;
      return { label: t('features.reports.heatmap.yearOption', { year }), value: String(year) };
    }),
  ];

  return (
    <div className="space-y-4">
      <Select
        options={rangeOptions}
        value={rangeKey}
        onChange={(e) => setRangeKey(e.target.value)}
        label={t('features.reports.heatmap.rangeLabel')}
        className="w-40"
      />
      {error && <p role="alert" className="text-sm text-[var(--expense)]">{error}</p>}
      {loading && !models ? (
        <div className="kawaii-sticker space-y-3 p-6" aria-busy="true">
          <div className="ui-skeleton h-40 w-full" />
          <div className="ui-skeleton h-40 w-full" />
        </div>
      ) : models ? (
        <>
          <HeatmapCard type="expense" model={models.expense} currency={baseCurrency} />
          <HeatmapCard type="income" model={models.income} currency={baseCurrency} />
        </>
      ) : null}
    </div>
  );
}
