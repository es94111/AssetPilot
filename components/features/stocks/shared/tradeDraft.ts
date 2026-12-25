// 買賣表單的內容、檢查與預覽。不碰畫面，直接用 node 測試。
import { isDayTradeTaxEffective } from '@/lib/twStockTaxRules';
import { isDate, type Dividend, type Holding, type Trade } from './model';
import { amountOf, estimateFee, estimateTax, parseNumber, previewSale, sellable, sum, type CostInput, type FeeSettings, type Room } from './tradeMath';

export interface TradeDraft {
  type: 'buy' | 'sell';
  date: string;
  shares: string;
  price: string;
  accountId: string;
  /** 空白代表自動算。 */
  fee: string;
  tax: string;
  dayTrade: boolean;
  note: string;
}
export type DraftError = 'shares' | 'whole' | 'price' | 'date' | 'fee' | 'tax' | 'over' | 'none';
export type DraftStock = Pick<Holding, 'market' | 'symbol' | 'stockType'>;

const text = (value: number | null | undefined) => (value === null || value === undefined ? '' : String(value));

export const emptyDraft = (type: TradeDraft['type'], date: string): TradeDraft =>
  ({ type, date, shares: '', price: '', accountId: '', fee: '', tax: '', dayTrade: false, note: '' });

/** 修改時的內容。手續費和自動算的一樣就留空白，改了股數或價格才會跟著重算。 */
export function draftOf(trade: Trade, stock: DraftStock, settings: FeeSettings | null): TradeDraft {
  const cost: CostInput = { ...stock, shares: Number(trade.shares), price: Number(trade.price), date: trade.date };
  const autoFee = settings !== null && estimateFee(cost, settings) === Number(trade.fee ?? 0);
  return {
    type: trade.type, date: trade.date, shares: text(trade.shares), price: text(trade.price), accountId: trade.account_id ?? '',
    fee: autoFee ? '' : text(trade.fee), tax: trade.type === 'buy' || Number(trade.tax_auto_calculated) === 1 ? '' : text(trade.tax),
    dayTrade: Number(trade.day_trade) === 1, note: trade.note ?? '',
  };
}

/** 現股當沖：台股的一般股票、用證券帳戶賣出，而且在優惠期間內。 */
export const canDayTrade = (draft: TradeDraft, stock: DraftStock, securities: boolean) =>
  draft.type === 'sell' && stock.market !== 'US' && stock.stockType === 'stock' && securities && isDayTradeTaxEffective(draft.date);

export interface TradePreview {
  amount: number | null;
  fee: number | null;
  tax: number | null;
  /** 買進要付的，或賣出會拿回的。 */
  total: number | null;
  /** 存好之後那一天剩下的股數。 */
  left: number | null;
  sale: { profit: number; rate: number | null } | null;
  room: Room | null;
}

export function previewOf(
  draft: TradeDraft, stock: DraftStock, settings: FeeSettings | null,
  records: { trades: readonly Trade[]; dividends: readonly Dividend[] } | null, excludeId?: string,
): TradePreview {
  const shares = parseNumber(draft.shares), price = parseNumber(draft.price), sell = draft.type === 'sell';
  const room = records && isDate(draft.date) ? sellable(records.trades, records.dividends, draft.date, excludeId) : null;
  const left = room && shares !== null ? sum(room.held, sell ? -shares : shares) : null;
  if (!shares || price === null) return { amount: null, fee: null, tax: null, total: null, left: shares ? left : null, sale: null, room };
  const cost: CostInput = { ...stock, shares, price, date: draft.date, dayTrade: draft.dayTrade };
  const fee = draft.fee.trim() ? parseNumber(draft.fee) : settings && estimateFee(cost, settings);
  const tax = !sell ? 0 : draft.tax.trim() ? parseNumber(draft.tax) : settings && estimateTax(cost, settings);
  const amount = amountOf(shares, price);
  const total = fee === null || tax === null ? null : sell ? sum(amount, -fee, -tax) : sum(amount, fee);
  const fits = room !== null && shares <= room.max;
  const sale = sell && fits && records && fee !== null && tax !== null
    ? previewSale(records.trades, records.dividends, { date: draft.date, shares, price, fee, tax }, excludeId) : null;
  return { amount, fee, tax, total, left, sale, room };
}

/** 哪些欄位不對。規則和伺服器相同，先在這裡說清楚。original 是正在修改的那一筆。 */
export function checkDraft(draft: TradeDraft, stock: DraftStock, room: Room | null, original?: Trade): Partial<Record<'date' | 'shares' | 'price' | 'fee' | 'tax', DraftError>> {
  const errors: ReturnType<typeof checkDraft> = {};
  const shares = parseNumber(draft.shares), price = parseNumber(draft.price);
  if (!isDate(draft.date)) errors.date = 'date';
  if (!shares) errors.shares = 'shares';
  else if (stock.market !== 'US' && !Number.isInteger(shares)) errors.shares = 'whole';
  else if (draft.type === 'sell' && room && shares > room.max) errors.shares = room.max > 0 ? 'over' : 'none';
  // 配股的買進本來就是 0 元，修改時可以維持。
  const free = original?.type === 'buy' && Number(original.price) === 0 && draft.type === 'buy';
  if (price === null || (price === 0 && !free)) errors.price = 'price';
  if (draft.fee.trim() && parseNumber(draft.fee) === null) errors.fee = 'fee';
  if (draft.type === 'sell' && draft.tax.trim() && parseNumber(draft.tax) === null) errors.tax = 'tax';
  return errors;
}

/** 送給伺服器的內容。手續費與稅空白時不送，由伺服器算。 */
export function bodyOf(draft: TradeDraft, stockId: string, dayTrade: boolean) {
  const sell = draft.type === 'sell';
  return {
    stockId, type: draft.type, date: draft.date, shares: parseNumber(draft.shares), price: parseNumber(draft.price),
    accountId: draft.accountId || null, note: draft.note.trim(), dayTrade: sell && dayTrade && draft.dayTrade,
    ...(draft.fee.trim() ? { fee: parseNumber(draft.fee) } : {}),
    ...(sell && draft.tax.trim() ? { tax: parseNumber(draft.tax) } : {}),
  };
}

/** 清單裡是不是剛送出的那一筆。known 是打開表單時就有的，不能算。 */
export const isSameTrade = (trade: Trade, body: ReturnType<typeof bodyOf>, known: ReadonlySet<string>) =>
  !known.has(trade.id) && trade.type === body.type && trade.date === body.date && Number(trade.shares) === body.shares && Number(trade.price) === body.price
  && (trade.account_id || null) === body.accountId && (trade.note ?? '').trim() === body.note;

/** 打開表單之後有沒有被別處改過。 */
export const sameRecord = <T extends object>(a: T, b: T, keys: readonly (keyof T)[]) => keys.every((key) => String(a[key] ?? '') === String(b[key] ?? ''));
export const TRADE_KEYS = ['type', 'date', 'shares', 'price', 'fee', 'tax', 'day_trade', 'account_id', 'note'] as const satisfies readonly (keyof Trade)[];
export const DIVIDEND_KEYS = ['date', 'cash_dividend', 'stock_dividend_shares', 'reinvest', 'reinvest_shares', 'reinvest_price', 'account_id', 'note'] as const satisfies readonly (keyof Dividend)[];
