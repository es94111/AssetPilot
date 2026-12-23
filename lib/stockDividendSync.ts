// 股利同步的判斷：哪些除權息要入帳、各領多少。不連資料庫也不連外，
// 案例寫在 server/testdata/rules/dividend-sync.json，Go 的 internal/dividends 也用同一份。

import Decimal from "decimal.js";
import { calcFifoLots, missingDividendShares, roundHalfCeil } from "./moneyDecimal.ts";
import { addDaysToIsoDate } from "./recurringSchedule.ts";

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

export interface RecordedDividend {
  date: string;
  note?: string | null;
  cash_dividend?: number | string | null;
  stock_dividend_shares?: number | string | null;
}

export interface DividendHolding {
  /** 依日期排序。price 與 note 用來認出配股產生的買進。 */
  txs: { date: string; type: string; shares: number; price?: number; note?: string | null }[];
  /** 已經有的股利，依日期排序。 */
  recorded: RecordedDividend[];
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

const sourceOf = (event: DividendEvent) => (event.market === "US" ? "Yahoo Finance" : "TWSE");

/**
 * 除權息日前一天收盤後的持股，算法和持股頁相同。given 是這次同步剛配到的股票。
 * 最後買進日是除權息日的前一個交易日，所以除權息日當天的買賣都不影響這次領多少。
 */
function sharesBeforeExDate(holding: DividendHolding, given: DividendHolding["txs"], exDate: string): Decimal {
  const before = (list: { date: string }[]) =>
    list.filter((row) => row.date < exDate) as unknown as Record<string, unknown>[];
  const txs = [...holding.txs, ...given].sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
  return calcFifoLots(before(txs)).totalShares
    .plus(missingDividendShares(before(holding.txs), before(holding.recorded)));
}

/** 一次除權息的金額、股數與備註。 */
function entitlement(event: DividendEvent, shares: Decimal, cashPerShare: number, stockPer1000: number) {
  const cash = shares.times(cashPerShare);
  const stock = shares.times(stockPer1000).div(1000);
  // 不滿一股的部分依公司法第 240 條由公司折付現金，金額要看公司公告，這裡不猜。
  const rest = stock.minus(stock.floor()).toDecimalPlaces(4, Decimal.ROUND_DOWN);
  return {
    // 上市櫃公司的現金股利計算至元，元以下捨去。美股到分。
    cashDividend: event.market === "US" ? roundHalfCeil(cash, 2) : cash.floor().toNumber(),
    stockDividendShares: stock.floor().toNumber(),
    hasRest: rest.gt(0),
    note: `${sourceOf(event)}自動同步（每股$${cashPerShare}${stockPer1000 > 0 ? `, 每千股配${stockPer1000}股` : ""}）${
      rest.gt(0) ? `；不滿一股的 ${rest} 股由公司折付現金，請依實際入帳金額調整` : ""}`,
  };
}

const MANUAL_WINDOW_DAYS = 90; // 除權息到發放通常在兩個月內

// 手動紀錄多半寫實際入帳日，台股從除權息到入帳可能要三、四個月。
const SIMILAR_WINDOW_DAYS = 120;

/**
 * recorded 是不是扣掉費用後的 cash。台股可能扣匯費（多為 10 元，這裡放寬到 30 元）和二代健保補充保費 2.11%，
 * 也可能是舊版四捨五入多出的 1 元；美股預扣稅最多 30%。
 */
function isSimilarCash(event: DividendEvent, cash: number, recorded: number): boolean {
  if (event.market === "US") return recorded >= cash * 0.7 - 0.01 && recorded <= cash + 0.01;
  return recorded >= Math.max(cash - 30 - cash * 0.0211, cash / 2) && recorded <= cash + 1;
}

// 排除種類明顯不同的紀錄：只有配股的不是除息，只有現金的不是除權。
function couldBe(event: DividendEvent, r: RecordedDividend): boolean {
  const cash = Number(r.cash_dividend) || 0;
  const shares = Number(r.stock_dividend_shares) || 0;
  if (event.type === "息") return cash > 0 || shares === 0;
  if (event.type === "權") return shares > 0 || cash === 0;
  return true;
}

/**
 * 判斷一檔股票的除權息是不是已經有紀錄。
 *
 * 紀錄的日期等於除權息日就算已經有，不管金額與種類，所以以前寫錯的紀錄不會再補一筆。
 * 另外兩種情況的紀錄日期不等於任何一次除權息，每筆只能抵一次：
 * - 同月的自動同步紀錄：使用者改過日期。
 * - 同月已有自動同步紀錄時，除權息當月到除權息日後 90 天內的手動紀錄：
 *   以前同月第二次會被略過，使用者可能已經依發放日自己補上。
 */
function createRecordMatcher(existing: RecordedDividend[]) {
  const recorded = [...existing];
  const used = new Set<RecordedDividend>();
  const dates = new Set<string>(); // 這檔股票所有的除權息日
  const has = (event: DividendEvent): boolean => {
    if (recorded.some((r) => r.date === event.date)) return true;
    const month = event.date.slice(0, 7);
    const isAuto = (r: RecordedDividend) => (r.note || "").includes(`${sourceOf(event)}自動同步`);
    const synced = (r: RecordedDividend) => r.date.startsWith(month) && isAuto(r);
    const use = (ok: (r: RecordedDividend) => boolean) => {
      const found = recorded.find((r) => !used.has(r) && !dates.has(r.date) && couldBe(event, r) && ok(r));
      if (found) used.add(found);
      return !!found;
    };
    if (use(synced)) return true;
    if (!recorded.some(synced)) return false;
    const until = addDaysToIsoDate(event.date, MANUAL_WINDOW_DAYS) ?? "";
    return use((r) => !isAuto(r) && r.date >= `${month}-01` && r.date <= until);
  };
  /** 除權息日之後金額相近或配股相同的手動紀錄。使用者可能照入帳日記過這一次，無法確定，所以要請使用者自己確認。 */
  const similar = (event: DividendEvent, cash: number, shares: number) => {
    const until = addDaysToIsoDate(event.date, SIMILAR_WINDOW_DAYS) ?? "";
    return recorded.find((r) =>
      !used.has(r) && !(r.note || "").includes("自動同步（每股$") && r.date > event.date && r.date <= until
      && ((cash > 0 && isSimilarCash(event, cash, Number(r.cash_dividend) || 0))
        || (shares > 0 && Math.floor(Number(r.stock_dividend_shares) || 0) === shares)));
  };
  return { dates, has, similar, add: (r: RecordedDividend) => void recorded.push(r) };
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
  const matchers = new Map<H, ReturnType<typeof createRecordMatcher>>();
  const given = new Map<H, DividendHolding["txs"]>(); // 這次剛配到的股票，後面的除權息也要計入
  const unknown = new Map<H, string>(); // 查不到除權明細的日期，之後的持股算不出來
  const ordered = [...events].sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
  for (const event of ordered) {
    const holding = holdingOf(event);
    if (!holding) continue;
    if (!matchers.has(holding)) matchers.set(holding, createRecordMatcher(holding.recorded));
    matchers.get(holding)?.dates.add(event.date);
  }
  for (const event of ordered) {
    const holding = holdingOf(event);
    const matcher = holding && matchers.get(holding);
    // 大多數的除權息都已經有紀錄，先排除就不必逐次重算持股。
    if (!holding || !matcher || holding.recorded.some((r) => r.date === event.date)) {
      plan.skipped++;
      continue;
    }
    const shares = sharesBeforeExDate(holding, given.get(holding) ?? [], event.date);
    if (shares.lte(0) || matcher.has(event)) {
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
        plan.errors.push(`${event.symbol} ${event.date} 無法取得除權明細，請稍後再同步，或手動新增這次的股利`);
        unknown.set(holding, event.date);
        continue;
      }
      cashPerShare = detail.cashDividendPerShare;
      stockPer1000 = detail.stockDividendPer1000;
    } else if (cashPerShare <= 0) {
      plan.skipped++;
      plan.errors.push(`${event.symbol} ${event.date} 的每股股利無法辨識，請手動新增這次的股利`);
      continue;
    }

    const { cashDividend, stockDividendShares, hasRest, note } = entitlement(event, shares, cashPerShare, stockPer1000);
    // 只配到不滿一股時也要留下紀錄，使用者才知道有一筆折付的現金要補上金額。
    if (cashDividend === 0 && stockDividendShares === 0 && !hasRest) {
      plan.skipped++;
      continue;
    }
    const similar = matcher.similar(event, cashDividend, stockDividendShares);
    if (similar) {
      const amounts = [
        Number(similar.cash_dividend) > 0 ? `現金 ${Number(similar.cash_dividend)} ${event.market === "US" ? "美元" : "元"}` : "",
        Number(similar.stock_dividend_shares) > 0 ? `配股 ${Number(similar.stock_dividend_shares)} 股` : "",
      ].filter(Boolean).join("、");
      plan.skipped++;
      plan.errors.push(`${event.symbol} ${event.date} 可能已經手動記過：${similar.date}、${amounts}。如果是不同的股利，請手動新增`);
      continue;
    }
    plan.records.push({ holding, event, cashDividend, stockDividendShares, note });
    matcher.add({ date: event.date, note, cash_dividend: cashDividend, stock_dividend_shares: stockDividendShares });
    if (stockDividendShares > 0)
      given.set(holding, [...(given.get(holding) ?? []), { date: event.date, type: "buy", shares: stockDividendShares }]);
  }
  return plan;
}
