import { addCalendarDays, isCalendarIsoDate, startOfWeek } from '@/lib/calendarDates';

/**
 * 清單的篩選條件，全部寫在網址上：可以分享、返回、重新整理。
 * 報表、行事曆、首頁的連結也用同一組參數，改名稱會讓它們失效。
 */
export type Filters = {
  type: string;
  accountId: string;
  categoryId: string;
  /** exact：只看直接記在父分類的，不含子分類。 */
  categoryMatch: string;
  /** report：依發票品項的分類計算，和支出報表的數字相同。 */
  categorySource: string;
  includedInStats: string;
  excludeTransfer: string;
  dateFrom: string;
  dateTo: string;
  keyword: string;
  tagIds: string;
  tagMode: string;
  sort: string;
};

export const UNCATEGORIZED = '__uncategorized__';
export const EMPTY_FILTERS: Filters = {
  type: '', accountId: '', categoryId: '', categoryMatch: '', categorySource: '', includedInStats: '', excludeTransfer: '',
  dateFrom: '', dateTo: '', keyword: '', tagIds: '', tagMode: '', sort: '',
};
export const FILTER_KEYS = Object.keys(EMPTY_FILTERS) as (keyof Filters)[];
export const TYPES = ['expense', 'income', 'transfer', 'future'];
/** 空字串是日期由新到舊。 */
export const SORTS = ['', 'date_asc', 'amount_desc', 'amount_asc'];

type Query = { get(name: string): string | null };

/** 互相矛盾或不完整的組合在這裡整理好，手寫的網址也不會查出奇怪的結果。 */
export function normalizeFilters(filters: Filters): Filters {
  const next = { ...filters };
  if (!TYPES.includes(next.type)) next.type = '';
  if ((next.excludeTransfer || next.includedInStats) && next.type === 'transfer') next.type = '';
  if (!next.categoryId) next.categoryMatch = next.categorySource = '';
  if (next.categoryMatch !== 'exact') next.categoryMatch = '';
  if (next.categorySource !== 'report') next.categorySource = '';
  if (!next.tagIds || next.tagMode !== 'all') next.tagMode = '';
  if (!isCalendarIsoDate(next.dateFrom)) next.dateFrom = '';
  if (!isCalendarIsoDate(next.dateTo)) next.dateTo = '';
  if (!SORTS.includes(next.sort)) next.sort = '';
  for (const key of ['includedInStats', 'excludeTransfer'] as const) if (next[key] !== '1') next[key] = '';
  return next;
}

export function readFilters(query: Query): Filters {
  return normalizeFilters(Object.fromEntries(FILTER_KEYS.map((key) => [key, query.get(key) ?? ''])) as Filters);
}

/** 沒有值的條件不寫進網址。 */
export function writeFilters(filters: Filters, params = new URLSearchParams()) {
  for (const key of FILTER_KEYS) {
    if (filters[key]) params.set(key, filters[key]);
    else params.delete(key);
  }
  return params;
}

export const splitIds = (ids: string) => ids.split(',').filter(Boolean);
export const toggleId = (ids: readonly string[], id: string) => (ids.includes(id) ? ids.filter((other) => other !== id) : [...ids, id]);
/** 有沒有任何條件。排序不算。 */
export const isFiltered = (filters: Filters) => FILTER_KEYS.some((key) => key !== 'sort' && filters[key]);

export type DatePreset = { id: 'today' | 'week' | 'month' | 'lastMonth' | 'threeMonths' | 'year'; from: string; to: string };

const monthStart = (date: string, offset = 0) => {
  const [year, month] = date.split('-').map(Number);
  return new Date(Date.UTC(year, month - 1 + offset, 1)).toISOString().slice(0, 10);
};
const monthEnd = (date: string, offset = 0) => addCalendarDays(monthStart(date, offset + 1), -1)!;

/** 常用的日期範圍。today 是帳本時區的今天。到期間的最後一天為止，預先記的交易才看得到。 */
export function datePresets(today: string): DatePreset[] {
  const monday = startOfWeek(today)!; // 和行事曆、首頁的月曆相同
  return [
    { id: 'today', from: today, to: today },
    { id: 'week', from: monday, to: addCalendarDays(monday, 6)! },
    { id: 'month', from: monthStart(today), to: monthEnd(today) },
    { id: 'lastMonth', from: monthStart(today, -1), to: monthEnd(today, -1) },
    { id: 'threeMonths', from: monthStart(today, -2), to: monthEnd(today) },
    { id: 'year', from: `${today.slice(0, 4)}-01-01`, to: `${today.slice(0, 4)}-12-31` },
  ];
}

/**
 * 網址代表的條件。什麼條件都沒寫時看帳本時區的這個月，這樣每個月打開都是新的月份；
 * 有其他條件但沒有日期（帳戶、標籤、舊書籤）就是全部日期，不會偷偷加上月份。
 * 自己選了全部日期、又沒有別的條件時，網址寫 period=all。不用 date，它是「記一筆」的日期。
 */
export function filtersFromUrl(query: Query, today: string): Filters {
  const filters = readFilters(query);
  if (isFiltered(filters) || query.get('period') === 'all') return filters;
  return { ...filters, dateFrom: monthStart(today), dateTo: monthEnd(today) };
}

/** filtersFromUrl 的反向：讀回來一定是同樣的條件。只看這個月時不寫日期。 */
export function filtersToUrl(filters: Filters, today: string, params = new URLSearchParams()) {
  const others = isFiltered({ ...filters, dateFrom: '', dateTo: '' });
  const thisMonth = !others && filters.dateFrom === monthStart(today) && filters.dateTo === monthEnd(today);
  writeFilters(thisMonth ? { ...filters, dateFrom: '', dateTo: '' } : filters, params);
  if (isFiltered(filters)) params.delete('period');
  else params.set('period', 'all');
  return params;
}

/** 剛好看一整個月時是 `2026-12`，否則是空字串。 */
export function monthOf({ dateFrom, dateTo }: Filters) {
  return dateFrom && dateFrom === monthStart(dateFrom) && dateTo === monthEnd(dateFrom) ? dateFrom.slice(0, 7) : '';
}
export const isOnlyMonth = (filters: Filters) => !!monthOf(filters) && !isFiltered({ ...filters, dateFrom: '', dateTo: '' });
/** 前一個月的第一天與最後一天。 */
export const previousMonth = (month: string) => ({ dateFrom: monthStart(`${month}-01`, -1), dateTo: monthEnd(`${month}-01`, -1) });

/**
 * 這個月還沒到的日期已經記了多少支出，合計裡包含它，首頁沒有。只在看本月時計算。
 * 每日小計只有讀到的日期才有：依日期由新到舊時，讀到今天就代表後面的日期都齊了；還不確定時回傳 0，不寫不準的數字。
 */
export function futureExpense(filters: Filters, today: string, rows: readonly { date: string }[], total: number, days: Record<string, { expense: number }>) {
  if (monthOf(filters) !== today.slice(0, 7)) return 0;
  if (rows.length < total && (filters.sort || !rows.some(({ date }) => date <= today))) return 0;
  return Object.entries(days).reduce((sum, [date, { expense }]) => (date > today ? sum + Number(expense) : sum), 0);
}

/** `12/24`，不是今年時加上年份。 */
export function shortDate(date: string, today: string) {
  const [year, month, day] = date.split('-').map(Number);
  return `${date.slice(0, 4) === today.slice(0, 4) ? '' : `${year}/`}${month}/${day}`;
}

/** `12/1–12/31`；只有一邊時留空另一邊，由畫面決定怎麼寫。 */
export function rangeText(from: string, to: string, today: string) {
  if (from && from === to) return shortDate(from, today);
  return `${from && shortDate(from, today)}–${to && shortDate(to, today)}`;
}
