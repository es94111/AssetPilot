'use client';

import { useCallback, useEffect, useId, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { apiGet } from '@/lib/clientApi';
import { Select } from '@/components/ui/Select';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { formatReportMoney, reportCurrencyFractionDigits } from '@/lib/reportCurrency';
import type { ReportRateInfo } from '@/lib/reportCurrencyRate';
import { todayInTimezone } from '@/lib/savingsGoal';
import {
  addDays,
  buildHeatmap,
  calendarYearRange,
  heatmapYears,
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
// 定期更新；一年份的查詢較重，間隔比其他報表分頁長，剛載入過也不會因切回視窗再查一次。
const POLL_INTERVAL_MS = 60_000;
const FOCUS_REFRESH_MIN_MS = 15_000;
// 深淺以主題的收入／支出色加不透明度呈現，淺色與深色主題都會跟著 CSS 變數切換。
// 不用 color-mix()：不支援的瀏覽器會把 SVG fill 當成黑色。
const LEVEL_OPACITY: Record<Exclude<HeatmapLevel, 0>, number> = { 1: 0.28, 2: 0.5, 3: 0.74, 4: 1 };
const EMPTY_FILL = 'var(--surface-subtle)';

function levelPaint(type: HeatmapType, level: HeatmapLevel) {
  if (level === 0) return { color: EMPTY_FILL, opacity: 1 };
  return { color: type === 'expense' ? 'var(--expense)' : 'var(--income)', opacity: LEVEL_OPACITY[level] };
}

/** 依顯示精度先四捨五入；不到最小單位的金額保留原值，照樣上色、可點，顯示為「< 最小單位」。 */
function roundForDisplay(dailyMap: Record<string, unknown> | null | undefined, currency: string) {
  const factor = 10 ** reportCurrencyFractionDigits(currency);
  const result: Record<string, number> = {};
  for (const [date, raw] of Object.entries(dailyMap || {})) {
    if (typeof raw !== 'number') continue;
    const amount = raw;
    if (!Number.isFinite(amount)) continue;
    const rounded = Math.round(amount * factor) / factor;
    result[date] = amount > 0 && rounded === 0 ? amount : rounded;
  }
  return result;
}

function transactionsHref(type: HeatmapType, date: string) {
  const params = new URLSearchParams({ type, dateFrom: date, dateTo: date, includedInStats: '1' });
  return `/finance/transactions?${params.toString()}`;
}

type HeatmapRange = 'rolling' | number;

function resolveRange(rangeKey: HeatmapRange, today: string) {
  if (rangeKey !== 'rolling') {
    const range = calendarYearRange(rangeKey);
    // 今年只算到今天，未來日期不會有實際收支。
    return range.to > today ? { from: range.from, to: today } : range;
  }
  return rollingYearRange(today);
}

interface HeatmapCardProps {
  type: HeatmapType;
  model: HeatmapModel;
  currency: string;
  /** 使用者選的範圍；只有它改變時才清掉選取與捲動位置，跨日更新時保留。 */
  rangeKey?: HeatmapRange;
}

export function HeatmapCard({ type, model, currency, rangeKey }: HeatmapCardProps) {
  const { t, locale } = useT();
  const router = useRouter();
  const tag = localeTag(locale);
  const hintId = useId();
  const scrollRef = useRef<HTMLDivElement>(null);
  const followLatest = useRef(true);
  const containerRef = useRef<HTMLDivElement>(null);
  const cellRefs = useRef(new Map<string, SVGRectElement>());
  // 只記日期，顯示時再從最新的 model 取格子，資料靜默更新後提示框也會跟著更新。
  const [activeDate, setActiveDate] = useState<string | null>(null);
  const [tooltipPos, setTooltipPos] = useState<{ x: number; y: number } | null>(null);
  const [announce, setAnnounce] = useState(false);
  const lastKeyboardDateRef = useRef<string | null>(null);
  // 觸控沒有滑鼠停留，第一下只選取格子讓金額看得到，同一格再點一下才開啟交易明細。
  const pointerTypeRef = useRef('mouse');
  const pointerDownRef = useRef(false);
  const touchSelectedRef = useRef<string | null>(null);
  const activeDateRef = useRef<string | null>(null);
  const tooltipRef = useRef<HTMLDivElement>(null);
  // 指標在圖外放開時也要清掉按下狀態。
  useEffect(() => {
    const release = () => { pointerDownRef.current = false; };
    window.addEventListener('pointerup', release);
    window.addEventListener('pointercancel', release);
    return () => {
      window.removeEventListener('pointerup', release);
      window.removeEventListener('pointercancel', release);
    };
  }, []);
  useEffect(() => { activeDateRef.current = activeDate; }, [activeDate]);

  const money = useCallback((amount: number) => {
    const unit = 10 ** -reportCurrencyFractionDigits(currency);
    // 有金額但不到最小單位時顯示「< NT$ 1」，不要看起來像 0。
    if (amount > 0 && amount < unit / 2) return `< ${formatReportMoney(unit, currency, tag)}`;
    return formatReportMoney(amount, currency, tag);
  }, [currency, tag]);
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
      amount: cell.level > 0 ? money(cell.amount) : t('features.reports.heatmap.noRecord'),
    }),
    [t, formatDate, money],
  );

  const width = LEFT_GUTTER + model.weeks.length * STEP + RIGHT_PADDING;
  const height = TOP_GUTTER + 7 * STEP;
  const title = type === 'expense' ? t('features.reports.heatmap.expenseTitle') : t('features.reports.heatmap.incomeTitle');
  const Icon = type === 'expense' ? KawaiiExpenseBerryIcon : KawaiiIncomeLeafIcon;

  // 最新的日期在右側；窄螢幕預設捲到最右邊，和 GitHub 一樣先看到最近的紀錄。
  // 換範圍時也清掉選取，避免沿用另一個範圍的日期。
  useEffect(() => {
    const node = scrollRef.current;
    followLatest.current = true;
    if (node) node.scrollLeft = node.scrollWidth;
    setActiveDate(null);
    setTooltipPos(null);
    lastKeyboardDateRef.current = null;
    touchSelectedRef.current = null;
  }, [rangeKey ?? `${model.from}|${model.to}`]);

  // 跨週新增一欄時，只替原本就停在最右側的使用者保持最新日期可見。
  useLayoutEffect(() => {
    const node = scrollRef.current;
    if (node && followLatest.current) node.scrollLeft = node.scrollWidth;
  }, [width]);

  const measure = useCallback((date: string) => {
    const rect = cellRefs.current.get(date);
    const container = containerRef.current;
    if (!rect || !container) return null;
    const cellBox = rect.getBoundingClientRect();
    const box = container.getBoundingClientRect();
    const view = scrollRef.current?.getBoundingClientRect() ?? box;
    // 格子已捲出可見範圍時不顯示提示框，免得它停在別的格子上方。
    if (cellBox.right <= view.left || cellBox.left >= view.right) return null;
    return { x: cellBox.left - box.left + cellBox.width / 2, y: cellBox.top - box.top };
  }, []);

  // 背景更新讓格子位置改變（例如滾動年份往後推一週）時，重新對準提示框。
  useEffect(() => {
    const date = activeDateRef.current;
    if (date) setTooltipPos(measure(date));
  }, [model, measure]);

  // 視窗縮放或轉向時圖會跟著縮放，重新對準提示框。
  useEffect(() => {
    const node = containerRef.current;
    if (!node || typeof ResizeObserver === 'undefined') return undefined;
    const observer = new ResizeObserver(() => {
      const date = activeDateRef.current;
      if (date) setTooltipPos(measure(date));
    });
    observer.observe(node);
    return () => observer.disconnect();
  }, [measure]);

  const selectDate = useCallback((date: string, fromKeyboard: boolean) => {
    if (fromKeyboard) {
      // 先捲動再量位置，提示框才會對準捲動後的格子。
      cellRefs.current.get(date)?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' });
      lastKeyboardDateRef.current = date;
    }
    setActiveDate(date);
    setTooltipPos(measure(date));
    // 鍵盤焦點仍在圖上時，滑鼠移入或移出也要朗讀 Enter 將開啟的日期。
    setAnnounce(fromKeyboard || document.activeElement === scrollRef.current);
  }, [measure]);

  const clearSelection = useCallback(() => {
    setActiveDate(null);
    setTooltipPos(null);
    setAnnounce(false);
    touchSelectedRef.current = null;
  }, []);

  function defaultDate() {
    const last = lastKeyboardDateRef.current;
    return last && cellsByDate.has(last) ? last : (model.maxDate || model.to);
  }

  function openDay(cell: HeatmapCell | undefined, newTab = false) {
    if (!cell || cell.level === 0) return;
    const href = transactionsHref(type, cell.date);
    if (newTab) window.open(href, '_blank', 'noopener');
    else router.push(href);
  }

  function onCellClick(event: React.MouseEvent<SVGRectElement>, cell: HeatmapCell) {
    if (pointerTypeRef.current !== 'mouse') {
      const secondTap = touchSelectedRef.current === cell.date;
      touchSelectedRef.current = cell.date;
      selectDate(cell.date, false);
      if (secondTap) openDay(cell);
      return;
    }
    selectDate(cell.date, false);
    openDay(cell, event.metaKey || event.ctrlKey || event.shiftKey);
  }

  function onKeyDown(event: React.KeyboardEvent<HTMLDivElement>) {
    const modified = event.altKey || event.metaKey || event.ctrlKey;
    // 保留瀏覽器的組合鍵（例如 Alt+← 上一頁）；只有 Ctrl/Cmd+Enter 用新分頁開啟。
    if (modified && !(event.key === 'Enter' && (event.metaKey || event.ctrlKey))) return;
    const current = activeDate && cellsByDate.has(activeDate) ? activeDate : defaultDate();
    const moves: Record<string, number> = { ArrowLeft: -7, ArrowRight: 7, ArrowUp: -1, ArrowDown: 1 };
    let next: string | null = null;
    if (event.key in moves && !(activeDate && cellsByDate.has(activeDate))) {
      // 還沒選取時，第一次按方向鍵先選預設日期。
      event.preventDefault();
      selectDate(defaultDate(), true);
      return;
    }
    if (event.key in moves) {
      // 上下只在同一週內移動，不跳到相鄰的欄。
      const weekday = cellsByDate.get(current)?.weekday;
      if ((event.key === 'ArrowUp' && weekday === 0) || (event.key === 'ArrowDown' && weekday === 6)) {
        event.preventDefault();
        return;
      }
      next = addDays(current, moves[event.key]);
    }
    else if (event.key === 'Home') next = model.from;
    else if (event.key === 'End') next = model.to;
    else if (event.key === 'Enter' || event.key === ' ') {
      // 鍵盤選取後即使捲出畫面也保留日期；還沒選取時先選預設日期。
      event.preventDefault();
      if (event.repeat) return;
      const cell = activeDate ? cellsByDate.get(activeDate) : undefined;
      if (cell) openDay(cell, modified);
      else selectDate(defaultDate(), true);
      return;
    } else {
      return;
    }
    event.preventDefault();
    if (next && cellsByDate.has(next)) selectDate(next, true);
  }

  function onFocus(event: React.FocusEvent<HTMLDivElement>) {
    // 只有鍵盤聚焦才選預設日期；滑鼠或觸控點格子時保留點到的格子。
    let keyboard: boolean;
    try {
      keyboard = event.currentTarget.matches(':focus-visible');
    } catch {
      // 不支援 :focus-visible 的瀏覽器，用是否正按著指標來判斷。
      keyboard = !pointerDownRef.current;
    }
    if (keyboard) selectDate(defaultDate(), true);
  }

  function onScroll() {
    const node = scrollRef.current;
    if (node) followLatest.current = node.scrollWidth - node.clientWidth - node.scrollLeft <= 1;
    if (activeDate) setTooltipPos(measure(activeDate));
  }

  function onPointerLeave(event: React.PointerEvent<SVGSVGElement>) {
    if (event.pointerType !== 'mouse') return;
    if (document.activeElement === scrollRef.current && lastKeyboardDateRef.current && cellsByDate.has(lastKeyboardDateRef.current)) {
      selectDate(lastKeyboardDateRef.current, false);
    } else {
      clearSelection();
    }
  }

  const activeCell = activeDate ? cellsByDate.get(activeDate) : undefined;
  const tooltipText = activeCell ? cellLabel(activeCell) : '';

  // 依提示框實際寬度夾在卡片左右邊界內，長日期或大金額也不會超出。
  useLayoutEffect(() => {
    const tip = tooltipRef.current;
    const container = containerRef.current;
    if (!tip || !container || !tooltipPos) return;
    const half = tip.offsetWidth / 2;
    const width = container.clientWidth;
    const x = half * 2 >= width ? width / 2 : Math.min(Math.max(tooltipPos.x, half), width - half);
    tip.style.left = `${x}px`;
  }, [tooltipPos, tooltipText]);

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
          onBlur={() => {
            // 切到其他視窗時保留鍵盤位置，回來後從原本的日期繼續。
            if (document.hasFocus()) lastKeyboardDateRef.current = null;
            clearSelection();
          }}
          onPointerDown={(event) => {
            pointerTypeRef.current = event.pointerType || 'mouse';
            pointerDownRef.current = true;
          }}
          onScroll={onScroll}
          className="overflow-x-auto rounded-xl pb-1 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[var(--focus-ring)]"
        >
          <svg
            viewBox={`0 0 ${width} ${height}`}
            width="100%"
            style={{ minWidth: width, maxWidth: width * 1.45 }}
            className="block h-auto"
            aria-hidden="true"
            onPointerLeave={onPointerLeave}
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
              const selected = activeDate === cell.date;
              return (
                <rect
                  key={cell.date}
                  data-date={cell.date}
                  ref={(node) => {
                    if (node) cellRefs.current.set(cell.date, node);
                    else cellRefs.current.delete(cell.date);
                  }}
                  x={LEFT_GUTTER + weekIndex * STEP}
                  y={TOP_GUTTER + cell.weekday * STEP}
                  width={CELL}
                  height={CELL}
                  rx={2.5}
                  fill={levelPaint(type, cell.level).color}
                  fillOpacity={levelPaint(type, cell.level).opacity}
                  stroke={selected ? 'var(--text)' : cell.level === 0 ? 'var(--border)' : 'none'}
                  strokeWidth={selected ? 1.5 : 1}
                  style={{ cursor: cell.level > 0 ? 'pointer' : 'default' }}
                  onPointerEnter={(event) => {
                    // 觸控用點選處理；只在滑鼠停留時顯示，避免 iOS 把第一下點擊吃掉。
                    if (event.pointerType === 'mouse') selectDate(cell.date, false);
                  }}
                  onClick={(event) => onCellClick(event, cell)}
                  onAuxClick={(event) => {
                    if (event.button === 1) openDay(cell, true);
                  }}
                />
              );
            }))}
          </svg>
        </div>

        {activeCell && tooltipPos && (
          <div
            ref={tooltipRef}
            role="presentation"
            className="pointer-events-none absolute z-10 -translate-x-1/2 -translate-y-full max-w-full w-max break-words rounded-lg bg-[var(--text)] px-2.5 py-1.5 text-xs font-medium text-[var(--surface)] shadow-md tabular-nums"
            style={{ left: tooltipPos.x, top: tooltipPos.y - 6 }}
          >
            {tooltipText}
          </div>
        )}
        <span className="sr-only" aria-live="polite">{activeCell && announce ? cellLabel(activeCell) : ''}</span>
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
                background: levelPaint(type, level).color,
                opacity: levelPaint(type, level).opacity,
                boxShadow: level === 0 ? 'inset 0 0 0 1px var(--border)' : undefined,
              }}
            />
          ))}
          <span>{t('features.reports.heatmap.more')}</span>
        </div>
      </div>
    </section>
  );
}

export interface ReportsHeatmapMeta {
  availableCurrencies?: string[];
  currency?: ReportRateInfo;
}

interface HeatmapSeries {
  /** 依顯示精度四捨五入後的每日金額，用來上色與顯示單日金額。 */
  daily: Record<string, number>;
  /** 伺服器算的合計，與其他報表分頁一致，不受逐日四捨五入影響。 */
  total: number | null;
}

interface HeatmapData {
  rangeKey: HeatmapRange;
  from: string;
  to: string;
  currency: string;
  expense: HeatmapSeries;
  income: HeatmapSeries;
}

function toSeries(response: { dailyMap?: Record<string, number>; total?: number }, currency: string): HeatmapSeries {
  const raw = response?.dailyMap || {};
  const total = Number(response?.total);
  return {
    daily: roundForDisplay(raw, currency),
    total: Number.isFinite(total) ? total : null,
  };
}

function seriesModel(series: HeatmapSeries, from: string, to: string): HeatmapModel {
  const model = buildHeatmap(series.daily, from, to);
  // 天數跟著有顏色的格子算，合計則用伺服器的總額。
  return { ...model, total: series.total ?? model.total };
}

export default function ReportsHeatmap({
  baseCurrency,
  userTimezone,
  initialToday,
  onMeta,
}: {
  baseCurrency: string;
  /** 與伺服器彙總相同的時區（帳本／使用者設定），決定「今天」是哪一天。 */
  userTimezone: string;
  /** 伺服器算好的今天，讓伺服器與瀏覽器第一次畫面一致，避免跨日時 hydration 不符。 */
  initialToday?: string;
  onMeta?: (meta: ReportsHeatmapMeta | null) => void;
}) {
  const { t } = useT();
  const [today, setToday] = useState(() => initialToday || todayInTimezone(userTimezone));
  const todayRef = useRef(today);
  useEffect(() => { todayRef.current = today; }, [today]);
  /** 重新計算今天；日期有變時回傳 true（範圍會跟著變，由載入的 effect 負責重新查詢）。 */
  const refreshToday = useCallback(() => {
    const next = todayInTimezone(userTimezone);
    if (next === todayRef.current) return false;
    todayRef.current = next;
    setToday(next);
    return true;
  }, [userTimezone]);
  useEffect(() => { refreshToday(); }, [refreshToday]);
  const years = useMemo(() => heatmapYears(today), [today]);
  const [selectedRange, setRangeKey] = useState<HeatmapRange>('rolling');
  // 跨年或帳本時區變更時，超出可選年份就立即切回最近一年。
  const rangeKey = selectedRange !== 'rolling' && years.includes(selectedRange) ? selectedRange : 'rolling';
  const [data, setData] = useState<HeatmapData | null>(null);
  // null 表示沒有錯誤；空字串代表失敗但沒有訊息，顯示通用的失敗文字。
  const [error, setError] = useState<string | null>(null);
  const currenciesRef = useRef<string[] | undefined>(undefined);
  const lastLoadAtRef = useRef(0);
  // 目前畫面上資料對應的「範圍選項｜幣別」，用來判斷能否在背景更新。
  const dataKeyRef = useRef('');
  // 進行中的請求範圍；背景更新只在範圍相同時讓位，範圍不同（例如跨日）就取代它。
  const inFlightRef = useRef<{ query: string; silent: boolean } | null>(null);
  const onMetaRef = useRef(onMeta);
  useEffect(() => { onMetaRef.current = onMeta; }, [onMeta]);
  // 離開熱力圖時清掉匯率資訊，並讓還沒回來的請求失效，避免之後又寫回舊幣別的資料。
  useEffect(() => () => {
    inFlightRef.current = null;
    onMetaRef.current?.(null);
  }, []);
  const range = useMemo(() => resolveRange(rangeKey, today), [rangeKey, today]);
  const load = useCallback(async (opts: { silent?: boolean } = {}) => {
    if (range.from > range.to) return;
    const query = `from=${range.from}&to=${range.to}&baseCurrency=${encodeURIComponent(baseCurrency)}`;
    let silent = !!opts.silent;
    // 同範圍的請求已在進行中就不重複送出（切回分頁時 focus 與 visibilitychange 會一起觸發）。
    if (silent && inFlightRef.current?.query === query) return;
    // 使用者觸發的載入還沒回來但範圍已改變時，取代它並沿用前景載入的錯誤處理。
    if (inFlightRef.current?.silent === false) silent = false;
    const request = { query, silent };
    inFlightRef.current = request;
    if (!silent) {
      setError(null);
      // 新的幣別或範圍還沒載好前，不顯示上一次的匯率來源，但保留可選的幣別清單。
      onMetaRef.current?.({ availableCurrencies: currenciesRef.current });
    }
    try {
      const [expense, income] = await Promise.all([
        apiGet(`/api/reports?type=expense&${query}`),
        apiGet(`/api/reports?type=income&${query}`),
      ]);
      if (inFlightRef.current !== request) return;
      lastLoadAtRef.current = Date.now();
      dataKeyRef.current = `${rangeKey}|${baseCurrency}`;
      setData({
        rangeKey,
        from: range.from,
        to: range.to,
        currency: baseCurrency,
        expense: toSeries(expense, baseCurrency),
        income: toSeries(income, baseCurrency),
      });
      setError(null);
      currenciesRef.current = expense?.availableCurrencies;
      onMetaRef.current?.({ availableCurrencies: expense?.availableCurrencies, currency: expense?.currency });
    } catch (e: any) {
      if (inFlightRef.current !== request) return;
      if (!silent) {
        setError(String(e?.message || ''));
        dataKeyRef.current = '';
        setData(null);
      }
    } finally {
      if (inFlightRef.current === request) inFlightRef.current = null;
    }
  }, [rangeKey, range.from, range.to, baseCurrency]);

  useEffect(() => {
    // 只有「今天」往後推（跨日）時在背景更新，舊圖留在畫面上；換範圍或幣別才顯示載入中。
    void load({ silent: dataKeyRef.current === `${rangeKey}|${baseCurrency}` });
  }, [load, rangeKey, baseCurrency]);

  useEffect(() => {
    function refreshVisible(event?: Event) {
      if (document.visibilityState !== 'visible') return;
      // 頁面放到隔天再回來時，最近一年的範圍也要跟著往後推；換日時交給載入的 effect 查新範圍。
      if (refreshToday()) return;
      if (event && Date.now() - lastLoadAtRef.current < FOCUS_REFRESH_MIN_MS) return;
      void load({ silent: true });
    }
    window.addEventListener('focus', refreshVisible);
    document.addEventListener('visibilitychange', refreshVisible);
    const timer = window.setInterval(() => refreshVisible(), POLL_INTERVAL_MS);
    return () => {
      window.removeEventListener('focus', refreshVisible);
      document.removeEventListener('visibilitychange', refreshVisible);
      window.clearInterval(timer);
    };
  }, [load, refreshToday]);

  // 只畫和目前選擇、幣別相符的資料（以資料自己的日期範圍繪製）；換範圍或幣別期間顯示載入中。
  const current = data && data.rangeKey === rangeKey && data.currency === baseCurrency ? data : null;
  const models = useMemo(() => current && {
    expense: seriesModel(current.expense, current.from, current.to),
    income: seriesModel(current.income, current.from, current.to),
  }, [current]);

  const rangeOptions = [
    { label: t('features.reports.heatmap.rollingYear'), value: 'rolling' },
    ...years.map((year) => ({ label: t('features.reports.heatmap.yearOption', { year }), value: String(year) })),
  ];

  return (
    <div className="space-y-4">
      <Select
        options={rangeOptions}
        value={rangeKey}
        onChange={(e) => setRangeKey(e.target.value === 'rolling' ? 'rolling' : Number(e.target.value))}
        label={t('features.reports.heatmap.rangeLabel')}
        className="w-40"
      />
      {error !== null ? (
        <p role="alert" className="text-sm text-[var(--expense)]">{error || t('features.reports.heatmap.loadFailed')}</p>
      ) : models ? (
        <>
          <HeatmapCard type="expense" model={models.expense} currency={baseCurrency} rangeKey={rangeKey} />
          <HeatmapCard type="income" model={models.income} currency={baseCurrency} rangeKey={rangeKey} />
        </>
      ) : (
        <div className="kawaii-sticker space-y-3 p-6" aria-busy="true">
          <div className="ui-skeleton h-40 w-full" />
          <div className="ui-skeleton h-40 w-full" />
        </div>
      )}
    </div>
  );
}
