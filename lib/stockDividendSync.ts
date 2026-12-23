// 股利同步的判斷：哪些除權息要入帳、各領多少。不連資料庫也不連外，
// 案例寫在 server/testdata/rules/dividend-sync.json，Go 的 internal/dividends 也用同一份。

export interface DividendEvent {
  market: string;
  symbol: string;
  date: string;
  /** 每股金額。證交所的「權息」是權值與息值的合計，不是現金股利。 */
  valuePerShare: number;
  /** 息、權、權息 */
  type: string;
  detailKey?: string;
}

export interface DividendDetail {
  cashDividendPerShare: number;
  stockDividendPer1000: number;
}

export interface DividendHolding {
  /** 依日期排序。 */
  txs: { date: string; type: string; shares: number }[];
  recorded: { date: string; note?: string | null }[];
}

export interface PlannedDividend<H> {
  holding: H;
  event: DividendEvent;
  cashDividend: number;
  stockDividendShares: number;
  note: string;
}

export interface DividendSyncPlan<H> {
  records: PlannedDividend<H>[];
  skipped: number;
  errors: string[];
  /** 還要先查這一筆的除權明細，查好後重新呼叫。有值時其他欄位都不能用。 */
  missing?: DividendEvent;
}

// 最後買進日是除權息日的前一個交易日，所以除權息日當天的買賣都不影響這次領多少。
export function sharesBeforeExDate(txs: DividendHolding["txs"], exDate: string): number {
  let shares = 0;
  for (const t of txs) {
    if (t.date >= exDate) continue;
    if (t.type === "buy") shares += t.shares;
    else shares -= t.shares;
  }
  return shares;
}

const sourceOf = (event: DividendEvent) => (event.market === "US" ? "Yahoo Finance" : "TWSE");

function isRecorded(event: DividendEvent, recorded: DividendHolding["recorded"]): boolean {
  return recorded.some(
    (r) =>
      r.date === event.date ||
      (r.date.startsWith(event.date.slice(0, 7)) && (r.note || "").includes(`${sourceOf(event)}自動同步`)),
  );
}

/**
 * detailOf 回傳 undefined 代表還沒查過，null 代表查不到。
 * 整個函式不等待，呼叫端可以在「讀取、判斷、寫入」之間不讓其他請求插進來。
 */
export function planDividendSync<H extends DividendHolding>(
  events: DividendEvent[],
  holdingOf: (event: DividendEvent) => H | undefined,
  detailOf: (event: DividendEvent) => DividendDetail | null | undefined,
): DividendSyncPlan<H> {
  const plan: DividendSyncPlan<H> = { records: [], skipped: 0, errors: [] };
  const added = new Map<H, DividendHolding["recorded"]>();
  const given = new Map<H, DividendHolding["txs"]>(); // 這次剛配到的股票，後面的除權息也要計入
  const unknown = new Map<H, string>(); // 查不到除權明細的日期，之後的持股算不出來
  const ordered = [...events].sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
  for (const event of ordered) {
    const holding = holdingOf(event);
    const shares = holding ? sharesBeforeExDate([...holding.txs, ...(given.get(holding) ?? [])], event.date) : 0;
    if (!holding || shares <= 0 || isRecorded(event, [...holding.recorded, ...(added.get(holding) ?? [])])) {
      plan.skipped++;
      continue;
    }

    const waiting = unknown.get(holding);
    if (waiting) {
      plan.skipped++;
      plan.errors.push(`${event.symbol} ${event.date} 要等 ${waiting} 的除權入帳才能計算，請稍後再同步，或手動新增 ${waiting} 的股利`);
      continue;
    }

    let cashPerShare = Number(event.valuePerShare) || 0;
    let stockPer1000 = 0;
    if (event.market !== "US" && event.type !== "息") {
      const detail = detailOf(event);
      if (detail === undefined) return { ...plan, missing: event };
      // 清單上的金額含有權值，沒有明細就不知道現金和配股各多少，留給下次同步。
      if (!detail) {
        plan.skipped++;
        plan.errors.push(`${event.symbol} ${event.date} 無法取得除權明細`);
        unknown.set(holding, event.date);
        continue;
      }
      cashPerShare = detail.cashDividendPerShare;
      stockPer1000 = detail.stockDividendPer1000;
    }

    const cashPrecision = event.market === "US" ? 100 : 1;
    const cashDividend = Math.round(shares * cashPerShare * cashPrecision) / cashPrecision;
    const stockDividendShares = stockPer1000 > 0 ? Math.round(((shares * stockPer1000) / 1000) * 100) / 100 : 0;
    if (cashDividend === 0 && stockDividendShares === 0) {
      plan.skipped++;
      continue;
    }
    const note = `${sourceOf(event)}自動同步（每股$${cashPerShare}${stockPer1000 > 0 ? `, 每千股配${stockPer1000}股` : ""}）`;
    plan.records.push({ holding, event, cashDividend, stockDividendShares, note });
    added.set(holding, [...(added.get(holding) ?? []), { date: event.date, note }]);
    if (stockDividendShares > 0)
      given.set(holding, [...(given.get(holding) ?? []), { date: event.date, type: "buy", shares: stockDividendShares }]);
  }
  return plan;
}
