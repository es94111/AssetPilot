// 啟用中的定期定額為什麼沒有買進。資料表沒有欄位可存，讀取清單時用進度和買進紀錄推算，不連外。
// 案例寫在 server/testdata/rules/stock-recurring-stop.json，Go 的 internal/stocks/stockapi 也用同一份。
import { queryAll } from "./db";
import { addDaysToIsoDate } from "./recurringSchedule";
import { calculateStockSharesForAmount, isValidStockShareQuantity } from "./stockMarket";
import { getNextStockRecurringDate, LAST_PERIOD_SQL } from "./stockRecurringHelpers";

export interface StockRecurringProgress {
  active: boolean;
  accountMissing: boolean;
  frequency: string;
  start: string;
  /** 已經處理到哪一期，包含跳過的。沒有處理過是空字串。 */
  lastPeriod: string;
  /** 最後一次買進是哪一期、在哪一天成交，沒有買過是空字串。 */
  boughtPeriod: string;
  boughtDate: string;
  amount: number;
  price: number; // 目前的股價，不知道是 0
  market: string;
}

export interface StockRecurringStop {
  /**
   * account：扣款帳戶已經刪除。waiting：停在 since，還沒取得股價。amount：金額不足一股。
   * skipped：since 那一期沒有買進，當天沒有成交或計畫暫停過。noPrice：同上，而且連續兩期以上、超過 30 天。
   */
  reason: "account" | "waiting" | "amount" | "skipped" | "noPrice";
  /** 從哪一期開始，扣款帳戶刪除後還沒遇到任何一期時是 null。 */
  since: string | null;
}

const WAITING_DAYS = 3; // 週末與時差會讓一期晚幾天才處理
const NO_PRICE_DAYS = 30;
const NO_PRICE_PERIODS = 2; // 每月或每年一期的計畫，只錯過一期不能說是可能下市
// 這天以前的買進沒有記是哪個計畫（v5.0.0 才開始記），認不出來的不能說沒有買。
const UNTRACKED_UNTIL = "2026-05-05";

export function getStockRecurringStop(p: StockRecurringProgress, today: string): StockRecurringStop | null {
  if (!p.active) return null;
  const next = (period: string) => getNextStockRecurringDate(period, p.frequency, p.start);
  const daysAgo = (days: number) => addDaysToIsoDate(today, -days) ?? "";
  // 順延到同一個交易日的幾期只買一次，不算沒有買進。
  const known = p.boughtDate || UNTRACKED_UNTIL;
  let missed = p.boughtPeriod ? next(p.boughtPeriod) : p.start;
  while (missed && missed <= known) missed = next(missed);
  const since = missed && missed <= p.lastPeriod ? missed : null;
  if (p.accountMissing) return { reason: "account", since };
  const due = p.lastPeriod ? next(p.lastPeriod) : p.start;
  if (due && due < daysAgo(WAITING_DAYS)) return { reason: "waiting", since: due };
  if (!since) return null;
  if (p.price > 0 && !isValidStockShareQuantity(calculateStockSharesForAmount(p.amount, p.price, p.market), p.market))
    return { reason: "amount", since };
  let periods = 0;
  for (let day: string | null = since; day && day <= p.lastPeriod && periods < NO_PRICE_PERIODS; day = next(day)) periods++;
  const long = periods >= NO_PRICE_PERIODS && since < daysAgo(NO_PRICE_DAYS);
  return { reason: long ? "noPrice" : "skipped", since };
}

/** 每個計畫的上次買進日與停住的原因。 */
export function listStockRecurringStops(
  userId: string,
  today: string,
): Map<string, { lastBoughtDate: string | null; stop: StockRecurringStop | null }> {
  const rows = queryAll(
    `SELECT r.id, r.is_active, r.frequency, r.freq, r.start_date, r.next_date, r.amount, r.shares, r.price, ${LAST_PERIOD_SQL} AS last_period,
            b.period AS bought_period, b.date AS bought_date, s.current_price, s.market,
            (TRIM(COALESCE(r.account_id, '')) <> '' AND NOT EXISTS (
              SELECT 1 FROM accounts a WHERE a.id = TRIM(r.account_id) AND a.user_id = r.user_id)) AS account_missing
       FROM stock_recurring r
       LEFT JOIN stocks s ON s.id = r.stock_id AND s.user_id = r.user_id
       LEFT JOIN LATERAL (SELECT MAX(t.period_start_date) AS period, MAX(t.date) AS date FROM stock_transactions t
                           WHERE t.recurring_plan_id = r.id AND t.user_id = r.user_id) b ON TRUE
      WHERE r.user_id = ?`,
    [userId],
  );
  return new Map(rows.map((r) => [String(r.id), {
    lastBoughtDate: (r.bought_date as string) || null,
    stop: getStockRecurringStop({
      active: Boolean(r.is_active),
      accountMissing: Boolean(r.account_missing),
      frequency: String(r.frequency || r.freq || ""),
      start: String(r.start_date || r.next_date || ""),
      lastPeriod: String(r.last_period || ""),
      boughtPeriod: String(r.bought_period || ""),
      boughtDate: String(r.bought_date || ""),
      amount: Number(r.amount) > 0 ? Number(r.amount) : Number(r.shares || 0) * Number(r.price || 0),
      price: Number(r.current_price) || 0,
      market: String(r.market || "TW"),
    }, today),
  }]));
}
