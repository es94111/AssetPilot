// 持股的資料格式與推算。畫面上的每個數字都從這裡來，不碰瀏覽器，直接用 node 測試。

export type Market = 'TW' | 'US';
export type StockType = 'stock' | 'etf' | 'warrant';

/** GET /api/stocks 的一檔。後面標「可能沒有」的欄位不知道時是 null，不能當成 0。 */
export interface Holding {
  id: string;
  symbol: string;
  name: string;
  market: Market;
  currency: string;
  stockType: StockType;
  note?: string | null;
  delisted: boolean;
  totalShares: number;
  /** 0 代表沒有股價。 */
  currentPrice: number;
  avgCost: number;
  totalCost: number;
  totalCostTwd: number;
  marketValue: number;
  marketValueTwd: number;
  estSellFee: number;
  estSellTax: number;
  /** 現在賣出大約拿回多少，已經扣掉手續費與稅。 */
  estimatedNet: number;
  /** 帳面損益，已經扣掉賣出時的手續費與稅。沒有股價時伺服器會回傳負的成本，要先看 isPriced。 */
  estimatedProfit: number;
  estimatedProfitTwd: number;
  returnRate: number;
  realizedPL: number;
  totalDividend: number;
  totalDividendTwd: number;
  dividendMonths?: number[];
  fxRateToTwd: number | null;
  /** 最後一次寫入的時間（毫秒），改名稱也會更新，所以只能當成「股價最晚是這時候的」。 */
  updatedAt?: number | null;
  previousClose?: number | null;
  /** 每股漲跌。 */
  dayChange?: number | null;
  dayChangePercent?: number | null;
  /**
   * 今天（quoteDate 那一天）真正賺賠多少，約當台幣。昨天就有的從昨收算，今天買的從買價算，今天賣的算到賣價。
   * 不知道時是 null，不能自己用每股漲跌乘股數。
   */
  dayGainTwd?: number | null;
  /** 現價是哪一個交易日的。 */
  quoteDate?: string | null;
  realizedPLTwd?: number | null;
}

export interface PortfolioSummary {
  totalMarketValue: number;
  totalCost: number;
  totalDividendTwd: number;
  /** 每一檔 dayGainTwd 的合計。 */
  dayChangeTwd?: number | null;
  dayChangePercent?: number | null;
  /** 有任何一檔不知道漲跌時是 false。 */
  dayChangeComplete?: boolean | null;
  /** 漲跌是哪一天的，週末會是星期五。 */
  dayDate?: string | null;
  /** 伺服器還在背景查漲跌，過幾秒再讀就會有。 */
  dayChangePending?: boolean | null;
  realizedTwd?: number | null;
  totalReturnTwd?: number | null;
}

export interface Portfolio { stocks: Holding[]; portfolioSummary: PortfolioSummary }

/** GET /api/stock-transactions 的一筆。 */
export interface Trade {
  id: string;
  stock_id: string;
  type: 'buy' | 'sell';
  date: string;
  shares: number;
  price: number;
  fee: number | null;
  tax: number | null;
  day_trade?: number | boolean | null;
  account_id?: string | null;
  note?: string | null;
  tax_auto_calculated?: number | boolean | null;
  linked_dividend_id?: string | null;
  created_at?: number | string | null;
}

/** GET /api/stock-dividends 的一筆。 */
export interface Dividend {
  id: string;
  stock_id: string;
  date: string;
  cash_dividend: number | null;
  stock_dividend_shares: number | null;
  reinvest?: number | boolean | null;
  reinvest_shares?: number | null;
  reinvest_price?: number | null;
  account_id?: string | null;
  note?: string | null;
}

/** 回應不是持股資料時（例如中間的伺服器回了網頁）是 null，不能當成沒有持股。 */
export function asPortfolio(data: unknown): Portfolio | null {
  const reply = data as Partial<Portfolio> | null;
  return Array.isArray(reply?.stocks) && reply.portfolioSummary && typeof reply.portfolioSummary === 'object' ? reply as Portfolio : null;
}

export const known = (value: unknown): value is number => typeof value === 'number' && Number.isFinite(value);
const add = (values: number[]) => values.reduce((sum, value) => sum + value, 0);

export const isHeld = (stock: Holding) => stock.totalShares > 0;
export const isPriced = (stock: Holding) => Number(stock.currentPrice) > 0;
/** 外幣沒有匯率時伺服器會用 1 代替，不能把美元當成台幣加起來。 */
export const hasRate = (stock: Holding) => stock.currency === 'TWD' || (known(stock.fxRateToTwd) && stock.fxRateToTwd > 0 && stock.fxRateToTwd !== 1);
/** 有股價也有匯率，才算得出台幣市值與損益。 */
export const isCounted = (stock: Holding) => isHeld(stock) && isPriced(stock) && hasRate(stock);

export const valueOf = (stock: Holding) => (isCounted(stock) ? stock.marketValueTwd : null);
export const profitOf = (stock: Holding) => (isCounted(stock) ? stock.estimatedProfitTwd : null);
/** 成本是 0（全部是配股）時沒有報酬率。 */
export const rateOf = (stock: Holding) => (isHeld(stock) && isPriced(stock) && stock.totalCost > 0 ? stock.returnRate : null);
/** 已賣出損益，約當台幣。伺服器還沒有給台幣金額時，台股用原本的數字；外幣有賣過就是不知道。 */
export const realizedOf = (stock: Holding) => (!hasRate(stock) ? (stock.realizedPL === 0 ? 0 : null) : known(stock.realizedPLTwd) ? stock.realizedPLTwd : !known(stock.realizedPL) ? null : stock.currency === 'TWD' || stock.realizedPL === 0 ? stock.realizedPL : null);
/** 已領股利，約當台幣。外幣沒有匯率時不知道。 */
export const dividendOf = (stock: Holding) => (hasRate(stock) || stock.totalDividend === 0 ? stock.totalDividendTwd : null);
/** 帳面＋已賣出＋已領股利，約當台幣。沒有持股時帳面是 0。 */
export function totalReturnOf(stock: Holding): number | null {
  const book = isHeld(stock) ? profitOf(stock) : 0, realized = realizedOf(stock), dividends = dividendOf(stock);
  return book === null || realized === null || dividends === null ? null : book + realized + dividends;
}
/** 報酬率用原幣算，匯率變動才不會混進去。invested 是買進的總成本（tradeMath 的 investedIn）。 */
export function totalRateOf(stock: Holding, invested: number): number | null {
  if (!(invested > 0) || (isHeld(stock) && !isPriced(stock))) return null;
  return (((isHeld(stock) ? stock.estimatedProfit : 0) + stock.realizedPL + stock.totalDividend) / invested) * 100;
}
/** 占全部股票的百分比。portfolioValue 是 totalsOf 的 value。 */
export function shareOf(stock: Holding, portfolioValue: number | null): number | null {
  const value = valueOf(stock);
  return value !== null && portfolioValue ? (value / portfolioValue) * 100 : null;
}
/** 今天賺賠多少錢，約當台幣。沒有股價或匯率時不知道。 */
export const dayGainOf = (stock: Holding) => (known(stock.dayGainTwd) && isPriced(stock) && hasRate(stock) ? stock.dayGainTwd : null);
/** 每股漲跌的百分比。 */
export const dayPercentOf = (stock: Holding) => (known(stock.dayChangePercent) && isPriced(stock) ? stock.dayChangePercent : null);

export interface Totals {
  /** 有股價的持股總市值。一檔都沒有時是 null。 */
  value: number | null;
  cost: number;
  /** 帳面損益：每一檔的加總，和清單上看到的加起來一樣。 */
  book: number | null;
  bookRate: number | null;
  realized: number | null;
  dividends: number | null;
  /** 帳面＋已賣出＋已領股利。少一項就是 null，不拿不完整的數字當成總報酬。 */
  total: number | null;
  held: number;
  unpriced: number;
  unrated: number;
  /** 今天的漲跌，只加知道的。一檔都不知道時是 null。 */
  day: number | null;
  dayPercent: number | null;
  /** 不知道今天漲跌、或沒有匯率可以換算的檔數。 */
  dayUnknown: number;
}

/** 頁首的總計。等式一定加得起來，因為三項和總報酬都從這裡算。 */
export function totalsOf({ stocks, portfolioSummary: summary }: Portfolio): Totals {
  const held = stocks.filter(isHeld), counted = held.filter(isCounted);
  const nothing = held.length === 0;
  const cost = add(counted.map((stock) => stock.totalCostTwd));
  const book = nothing ? 0 : counted.length ? add(counted.map((stock) => stock.estimatedProfitTwd)) : null;
  const each = stocks.map(realizedOf);
  // 沒有匯率時伺服器用 1 換算，它的合計就混進了外幣，不能直接用。
  const mixed = (key: 'realizedPL' | 'totalDividend') => stocks.some((stock) => !hasRate(stock) && stock[key] !== 0);
  const realized = known(summary.realizedTwd) && !mixed('realizedPL') ? summary.realizedTwd : each.includes(null) ? null : Math.round(add(each as number[]));
  const dividends = known(summary.totalDividendTwd) && !mixed('totalDividend') ? summary.totalDividendTwd : null;
  // 下市的本來就沒有當日漲跌，不算少。
  const trading = held.filter((stock) => !stock.delisted), moved = trading.filter((stock) => dayPercentOf(stock) !== null), foreign = moved.filter((stock) => !hasRate(stock));
  // 混進來的外幣要扣掉。不知道是多少、或扣掉就沒有剩下的，就是不知道。
  const day = known(summary.dayChangeTwd) && (!foreign.length || (foreign.length < moved.length && foreign.every((stock) => known(stock.dayGainTwd)))) ? summary.dayChangeTwd - add(foreign.map((stock) => stock.dayGainTwd as number)) : null;
  return {
    value: nothing ? 0 : counted.length ? add(counted.map((stock) => stock.marketValueTwd)) : null,
    cost, book, bookRate: book !== null && cost > 0 ? (book / cost) * 100 : null, realized, dividends,
    total: book !== null && realized !== null && dividends !== null ? book + realized + dividends : null,
    held: held.length,
    unpriced: held.filter((stock) => !isPriced(stock)).length,
    unrated: held.filter((stock) => isPriced(stock) && !hasRate(stock)).length,
    day, dayPercent: day !== null && !foreign.length && known(summary.dayChangePercent) ? summary.dayChangePercent : null,
    dayUnknown: trading.length - moved.length + foreign.length,
  };
}

// ── 日期 ──

const DAY = 86_400_000;
const dayNumber = (date: string) => Date.parse(`${date}T00:00:00Z`) / DAY;
export const isDate = (value: unknown): value is string => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && !Number.isNaN(dayNumber(value));
export const daysFrom = (from: string, to: string) => Math.round(dayNumber(to) - dayNumber(from));
export const shiftDays = (date: string, days: number) => new Date((dayNumber(date) + days) * DAY).toISOString().slice(0, 10);

/** 幾天前的寫法：今天、一週內寫星期、再早寫日期。kind 由畫面換成文字。 */
export function dayName(date: string, today: string): { kind: 'today' } | { kind: 'weekday'; day: number } | { kind: 'date'; text: string } {
  const ago = daysFrom(date, today);
  if (ago === 0) return { kind: 'today' };
  if (ago > 0 && ago < 7) return { kind: 'weekday', day: new Date(`${date}T00:00:00Z`).getUTCDay() };
  const text = `${Number(date.slice(5, 7))}/${Number(date.slice(8))}`;
  return { kind: 'date', text: date.slice(0, 4) === today.slice(0, 4) ? text : `${date.slice(0, 4)}/${text}` };
}

/** 週末加連假最多幾天沒有開市。超過就當成股價沒有更新。 */
const CLOSED_DAYS = 5;

/**
 * 股價是不是舊的。同一個市場裡別檔已經有更新的交易日，或超過五天沒有更新都算。
 * 伺服器沒有給交易日時，用最後寫入的時間：股價只會更舊，不會更新。
 */
export function staleSince(stock: Holding, stocks: readonly Holding[], today: string, dateOf: (ms: number) => string): string | null {
  if (!isPriced(stock) || !isHeld(stock)) return null;
  const date = isDate(stock.quoteDate) ? stock.quoteDate : Number(stock.updatedAt) > 0 ? dateOf(Number(stock.updatedAt)) : null;
  if (!date) return null;
  const newest = stocks.reduce((latest, other) => (other.market === stock.market && isDate(other.quoteDate) && other.quoteDate > latest ? other.quoteDate : latest), '');
  if (isDate(stock.quoteDate) && newest > date) return date;
  return daysFrom(date, today) > CLOSED_DAYS ? date : null;
}

// ── 排序 ──

export const SORTS = ['value', 'day', 'profit', 'rate', 'name'] as const;
export type SortKey = (typeof SORTS)[number];
export interface Sort { key: SortKey; reverse: boolean }

export function parseSort(text: string | null): Sort {
  const [key, order] = (text ?? '').split(':');
  return (SORTS as readonly string[]).includes(key) ? { key: key as SortKey, reverse: order === 'reverse' } : { key: 'value', reverse: false };
}
export const writeSort = ({ key, reverse }: Sort) => (reverse ? `${key}:reverse` : key);

/** 不知道的排在最後面，不管由大到小或由小到大。 */
export function sortHoldings(stocks: readonly Holding[], { key, reverse }: Sort): Holding[] {
  const name = (a: Holding, b: Holding) => (a.name || a.symbol).localeCompare(b.name || b.symbol, 'zh-Hant') || a.symbol.localeCompare(b.symbol);
  const turn = reverse ? -1 : 1;
  if (key === 'name') return [...stocks].sort((a, b) => name(a, b) * turn);
  const read = { value: valueOf, day: dayPercentOf, profit: profitOf, rate: rateOf }[key];
  return [...stocks].sort((a, b) => {
    const x = read(a), y = read(b);
    if (x === null || y === null) return x === y ? name(a, b) : x === null ? 1 : -1;
    return (y - x) * turn || name(a, b);
  });
}

/** 電腦右邊沒有選的時候先看哪一檔：市值最大、有走勢圖（台股）的。 */
export function firstToShow(stocks: readonly Holding[]): Holding | undefined {
  const held = sortHoldings(stocks.filter(isHeld), { key: 'value', reverse: false });
  return held.find((stock) => stock.market !== 'US' && isPriced(stock)) ?? held[0] ?? stocks[0];
}
