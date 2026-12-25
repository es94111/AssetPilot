// 交易、股利、損益三頁共用的篩選與分組。不碰畫面，直接用 node 測試。
import type { Dividend, Holding, Trade } from './model';
import { amountOf, sum } from './tradeMath';

/** 清單 API 會把股票的名稱、代號與幣別一起帶回來。 */
export interface Listed { symbol?: string | null; stock_name?: string | null; market?: string | null; currency?: string | null }
export type ListedTrade = Trade & Listed;
export type ListedDividend = Dividend & Listed;

export interface RecordFilter { keyword: string; stockId: string; from: string; to: string }
export const isFiltered = ({ keyword, stockId, from, to }: RecordFilter) => Boolean(keyword.trim() || stockId || from || to);

/** 名稱或代號有這幾個字。 */
export function matchesStock(keyword: string, name: string | null | undefined, symbol: string | null | undefined) {
  const words = keyword.trim().toLowerCase();
  return !words || (name ?? '').toLowerCase().includes(words) || (symbol ?? '').toLowerCase().includes(words);
}
export const matchesRecord = (row: { date: string; stock_id: string } & Listed, { keyword, stockId, from, to }: RecordFilter) =>
  (!stockId || row.stock_id === stockId) && (!from || row.date >= from) && (!to || row.date <= to) && matchesStock(keyword, row.stock_name, row.symbol);

export interface Month<T> { /** YYYY-MM */ id: string; rows: T[] }
/** 依月份分組，月份與裡面的先後都照原本的順序。 */
export function groupByMonth<T>(rows: readonly T[], dateOf: (row: T) => string): Month<T>[] {
  const months = new Map<string, T[]>();
  for (const row of rows) {
    const id = dateOf(row).slice(0, 7);
    const list = months.get(id);
    if (list) list.push(row); else months.set(id, [row]);
  }
  return [...months].map(([id, list]) => ({ id, rows: list }));
}

/** 配股或股利再買進產生的那一筆，只能從股利紀錄修改，也不能單獨刪除。規則和伺服器的 FromDividend 相同。 */
export const fromDividend = (trade: Trade) =>
  trade.type === 'buy' && Boolean(trade.linked_dividend_id || (Number(trade.price) === 0 && /^\s*(\[SYNTH\] )?股票股利/.test(trade.note ?? '')));

/** 買進付了多少、賣出拿回多少，手續費與稅都算進去。 */
export function tradeTotal(trade: Trade): number {
  const amount = amountOf(Number(trade.shares), Number(trade.price)), fee = Number(trade.fee ?? 0);
  return trade.type === 'sell' ? sum(amount, -fee, -Number(trade.tax ?? 0)) : sum(amount, fee);
}

export interface TradeSums { currency: string; bought: number; sold: number; cost: number }
/** 買進、賣出、費用各多少。不同幣別分開算，台幣排最前面。 */
export function sumTrades(trades: readonly ListedTrade[]): TradeSums[] {
  const by = new Map<string, TradeSums>();
  for (const trade of trades) {
    const currency = trade.currency || 'TWD';
    const old = by.get(currency) ?? { currency, bought: 0, sold: 0, cost: 0 };
    const total = tradeTotal(trade);
    by.set(currency, {
      currency, bought: trade.type === 'buy' ? sum(old.bought, total) : old.bought, sold: trade.type === 'sell' ? sum(old.sold, total) : old.sold,
      cost: sum(old.cost, Number(trade.fee ?? 0), Number(trade.tax ?? 0)),
    });
  }
  return [...by.values()].sort((a, b) => Number(b.currency === 'TWD') - Number(a.currency === 'TWD') || a.currency.localeCompare(b.currency));
}

/** 台幣不寫幣別。 */
export const foreign = (currency: string | null | undefined) => (currency && currency !== 'TWD' ? currency : undefined);
export const nameOf = (row: Listed) => row.stock_name || row.symbol || '';
export const stockName = (stock: Pick<Holding, 'name' | 'symbol'>) => stock.name || stock.symbol;

export const PAGE_SIZES = [10, 20, 50, 100, 200] as const;
/** 第幾頁。篩選後變少、刪到這一頁空了，就停在最後一頁。 */
export function pageOf<T>(rows: readonly T[], page: number, size: number) {
  const pages = Math.max(1, Math.ceil(rows.length / size)), current = Math.min(Math.max(1, Math.trunc(page) || 1), pages);
  return { rows: rows.slice((current - 1) * size, current * size), page: current, pages };
}
