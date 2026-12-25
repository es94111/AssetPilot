// 手續費、交易稅、可以賣幾股、這次賣出賺賠多少。規則和伺服器相同：
// server/internal/stocks/fees.go、fifo.go、holdings.go、unbooked.go。用十進位計算，不會少 1 元。
import Decimal from 'decimal.js';
import { isBondEtfTaxExempt, resolveSellTaxRate } from '@/lib/twStockTaxRules';
import type { Dividend, Market, StockType, Trade } from './model';

const D = Decimal.clone({ precision: 60 });
type Dec = InstanceType<typeof D>;

/** 輸入框的文字轉成數字。空白、看不懂、無限大都是 null。逗號可以有。 */
export function parseNumber(text: string): number | null {
  const plain = text.replace(/[,，\s]/g, '').replace(/[０-９．]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0xfee0));
  if (!/^(\d+\.?\d*|\.\d+)$/.test(plain)) return null;
  const value = Number(plain);
  return Number.isFinite(value) ? value : null;
}

/** GET /api/stock-settings。 */
export interface FeeSettings {
  feeRate: number; feeDiscount: number; feeMinLot: number; feeMinOdd: number;
  sellTaxRateStock: number; sellTaxRateEtf: number; sellTaxRateWarrant: number; sellTaxMin: number;
}

export interface CostInput {
  shares: number; price: number; market: Market; stockType: StockType; symbol: string; date: string; dayTrade?: boolean;
}

function charge(amount: Dec, market: Market, minimum: number, ...rates: number[]): number {
  if (market === 'US' || amount.lte(0)) return 0;
  return D.max(rates.reduce((sum: Dec, rate) => sum.mul(rate), amount).floor(), minimum).toNumber();
}

export function estimateFee({ shares, price, market }: CostInput, settings: FeeSettings): number {
  return charge(new D(shares).mul(price), market, shares < 1000 ? settings.feeMinOdd : settings.feeMinLot, settings.feeRate, settings.feeDiscount);
}

/** 只有賣出才要交易稅。 */
export function estimateTax({ shares, price, market, stockType, symbol, date, dayTrade = false }: CostInput, settings: FeeSettings): number {
  if (market === 'US' || isBondEtfTaxExempt(stockType, symbol, date)) return 0;
  const base = { stock: settings.sellTaxRateStock, etf: settings.sellTaxRateEtf, warrant: settings.sellTaxRateWarrant }[stockType] ?? settings.sellTaxRateStock;
  return charge(new D(shares).mul(price), market, settings.sellTaxMin, resolveSellTaxRate(stockType, base, dayTrade, date));
}

// ── 持股與成本 ──

interface Move { id: string; date: string; sell: boolean; shares: Dec; price: Dec; fee: Dec; tax: Dec }
const dec = (value: number | null | undefined) => new D(Number.isFinite(Number(value)) ? Number(value) : 0);
const near = (value: Dec) => value.abs().lt(0.001);

/** 舊資料只有股利紀錄、沒有對應買進的配股，要當成單價 0 的買進。對應 UnbookedDividends。 */
function unbooked(trades: readonly Trade[], dividends: readonly Dividend[]): Move[] {
  const open = dividends.filter((d) => Number(d.stock_dividend_shares) > 0).map((d) => ({ id: d.id, date: d.date, left: dec(d.stock_dividend_shares) }))
    .sort((a, b) => a.date.localeCompare(b.date) || (a.id < b.id ? -1 : 1));
  if (!open.length) return [];
  const take = (gap: (typeof open)[number], shares: Dec) => {
    gap.left = gap.left.sub(shares);
    if (gap.left.lt(0) || near(gap.left)) gap.left = new D(0);
  };
  const free: Trade[] = [];
  for (const trade of trades) {
    if (trade.type !== 'buy' || Number(trade.price) !== 0) continue;
    const linked = trade.linked_dividend_id && open.find((gap) => gap.id === trade.linked_dividend_id);
    if (linked) take(linked, dec(trade.shares));
    else free.push(trade);
  }
  let spare = new D(0);
  for (const trade of free) {
    const shares = dec(trade.shares);
    const same = !trade.linked_dividend_id && open.find((gap) => gap.date === trade.date && gap.left.gt(0) && near(gap.left.sub(shares)));
    if (same) same.left = new D(0);
    else if (/\[SYNTH\] 股票股利|股票股利配發/.test(trade.note ?? '')) spare = spare.add(shares);
  }
  return open.flatMap((gap) => {
    const used = D.min(spare, gap.left);
    spare = spare.sub(used);
    take(gap, used);
    return gap.left.gt(0) ? [{ id: `dividend:${gap.id}`, date: gap.date, sell: false, shares: gap.left, price: new D(0), fee: new D(0), tax: new D(0) }] : [];
  });
}

/** 依日期、建立時間、識別碼排好的進出。清單的先後不拘。 */
function movesOf(trades: readonly Trade[], dividends: readonly Dividend[]): Move[] {
  const ordered = [...trades].sort((a, b) => a.date.localeCompare(b.date) || Number(a.created_at ?? 0) - Number(b.created_at ?? 0) || (a.id < b.id ? -1 : 1));
  const moves = ordered.map((trade): Move => ({
    id: trade.id, date: trade.date, sell: trade.type === 'sell', shares: dec(trade.shares), price: dec(trade.price), fee: dec(trade.fee), tax: dec(trade.tax),
  }));
  return [...moves, ...unbooked(ordered, dividends)].sort((a, b) => a.date.localeCompare(b.date)); // sort 是穩定的，配股排在同一天最後
}

/** 每個有變動的日子收盤時的持股。同一天的買賣可以互抵，所以只看收盤。 */
function closings(moves: readonly Move[]): { date: string; held: Dec }[] {
  const days: { date: string; held: Dec }[] = [];
  let held = new D(0);
  for (const move of moves) {
    held = move.sell ? held.sub(move.shares) : held.add(move.shares);
    const last = days.at(-1);
    if (last?.date === move.date) last.held = held;
    else days.push({ date: move.date, held });
  }
  return days;
}

export interface Room {
  /** 那一天最多可以賣幾股。 */
  max: number;
  /** 那一天收盤的持股。 */
  held: number;
  /** 後來又賣掉，所以能賣的比當天持股少。 */
  limitedLater: boolean;
}

/**
 * 某一天最多能賣幾股：不能超過那天收盤的持股，也不能讓之後任何一天變成負的。
 * excludeId 是正在修改的那一筆，先當成不存在。
 */
export function sellable(trades: readonly Trade[], dividends: readonly Dividend[], date: string, excludeId?: string): Room {
  const days = closings(movesOf(trades.filter((trade) => trade.id !== excludeId), dividends));
  const held = days.filter((day) => day.date <= date).at(-1)?.held ?? new D(0);
  const max = days.filter((day) => day.date > date).reduce((least, day) => D.min(least, day.held), held);
  return { max: D.max(max, 0).toNumber(), held: D.max(held, 0).toNumber(), limitedLater: max.lt(held) };
}

/** 對應 SettleOrder：同一天持股不足時先算買進，再算賣出。 */
function settle(moves: readonly Move[]): Move[] {
  const out: Move[] = [], moved = new Set<number>();
  let held = new D(0);
  moves.forEach((move, i) => {
    if (moved.has(i)) return;
    if (move.sell) {
      for (let j = i + 1; move.shares.gt(held) && j < moves.length && moves[j].date === move.date; j += 1) {
        if (moves[j].sell || moved.has(j)) continue;
        moved.add(j);
        out.push(moves[j]);
        held = held.add(moves[j].shares);
      }
      held = D.max(held.sub(move.shares), 0);
    } else held = held.add(move.shares);
    out.push(move);
  });
  return out;
}

/** 依先買先賣走一遍，每次賣出交出這次的成本。give 回傳 true 就停。 */
function eachSale(moves: readonly Move[], give: (sale: Move, cost: Dec) => boolean | void) {
  const lots: { shares: Dec; price: Dec; fee: Dec }[] = [];
  let first = 0; // 還有剩的最早一批
  for (const move of settle(moves)) {
    if (!move.sell) {
      lots.push({ shares: move.shares, price: move.price, fee: move.fee });
      continue;
    }
    let cost = new D(0), remaining = move.shares;
    while (remaining.gt(0) && first < lots.length) {
      const lot = lots[first], used = D.min(remaining, lot.shares);
      const fee = lot.shares.gt(0) ? lot.fee.mul(used).div(lot.shares) : new D(0);
      cost = cost.add(used.mul(lot.price)).add(fee);
      lot.fee = lot.fee.sub(fee);
      lot.shares = lot.shares.sub(used);
      remaining = remaining.sub(used);
      if (lot.shares.lte(0)) first += 1;
    }
    if (give(move, cost)) return;
  }
}
const profitOf = (sale: Move, cost: Dec) => sale.shares.mul(sale.price).sub(sale.fee).sub(sale.tax).sub(cost);

/** 每一筆賣出賺賠多少，用識別碼查。整檔股票只走一遍，紀錄再多也不會越來越慢。 */
export function saleProfits(trades: readonly Trade[], dividends: readonly Dividend[]): Map<string, number> {
  const profits = new Map<string, number>();
  eachSale(movesOf(trades, dividends), (sale, cost) => { profits.set(sale.id, profitOf(sale, cost).toNumber()); });
  return profits;
}

export interface SalePreview { cost: number; profit: number; rate: number | null }

/** 這次賣出的成本與賺賠，先買的先賣，和伺服器記的已賣出損益同一套算法。 */
export function previewSale(
  trades: readonly Trade[], dividends: readonly Dividend[],
  sale: { date: string; shares: number; price: number; fee: number; tax: number }, excludeId?: string,
): SalePreview {
  const old = trades.find((trade) => trade.id === excludeId);
  const NEW = '~new';
  const draft: Trade = { id: NEW, stock_id: '', type: 'sell', ...sale, created_at: old?.created_at ?? Number.MAX_SAFE_INTEGER };
  let result: SalePreview = { cost: 0, profit: 0, rate: null };
  eachSale(movesOf([...trades.filter((trade) => trade.id !== excludeId), draft], dividends), (move, cost) => {
    if (move.id !== NEW) return false;
    const profit = profitOf(move, cost);
    result = { cost: cost.toNumber(), profit: profit.toNumber(), rate: cost.gt(0) ? profit.div(cost).mul(100).toNumber() : null };
    return true;
  });
  return result;
}

/** 買進這檔股票一共花了多少（含手續費），已經賣掉的也算。用來算含股利的報酬率。 */
export const investedIn = (trades: readonly Trade[]) =>
  trades.filter((trade) => trade.type === 'buy').reduce((sum, trade) => sum.add(dec(trade.shares).mul(dec(trade.price))).add(dec(trade.fee)), new D(0)).toNumber();

/** 成交金額，四捨五入到分，畫面再依幣別決定小數。 */
export const amountOf = (shares: number, price: number) => new D(shares).mul(price).toDecimalPlaces(2).toNumber();
export const sum = (...values: number[]) => values.reduce((total, value) => total.add(value), new D(0)).toNumber();
