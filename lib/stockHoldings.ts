// 股票交易與股利變更前的持股檢查。對應 Go 的 server/internal/stocks/holdings.go，兩邊要一起改。
import Decimal from "decimal.js";
import { queryAll } from "./db";
import { withUnbookedStockDividends } from "./moneyDecimal";

type Row = Record<string, unknown>;

// 股數最多 17 位有效數字，加總時不能捨入，否則剛好賣完會變成負的極小數。
const Exact = Decimal.clone({ precision: 60 });

/**
 * 一檔股票到 through 為止的交易，依日期排序，包含只有股利紀錄、沒有買進的配股。損益、報表與持股都用這份清單。
 *
 * 一定要先用整本帳配對股利與買進，再看 through 那天有多少。買進可能被改到比較晚的日期，
 * 只用 through 以前的資料配對，會以為那次配股沒有買進，股數就多算了。
 */
export function listStockTrades(userId: string, stockId: string, through = "9999-12-31"): Row[] {
  return withUnbookedStockDividends(
    queryAll(
      "SELECT * FROM stock_transactions WHERE stock_id = ? AND user_id = ? ORDER BY date, created_at, id",
      [stockId, userId],
    ),
    queryAll(
      "SELECT id, date, stock_dividend_shares FROM stock_dividends WHERE stock_id = ? AND user_id = ? AND stock_dividend_shares > 0 ORDER BY date, id",
      [stockId, userId],
    ),
  ).filter((t) => String(t.date) <= through);
}

/** 每個有變動的日子收盤時的持股，依日期排序。 */
function closings(trades: Row[], dividends: Row[]): Array<{ date: string; held: Decimal }> {
  const sorted = [...trades].sort((a, b) => (String(a.date) < String(b.date) ? -1 : String(a.date) > String(b.date) ? 1 : 0));
  const out: Array<{ date: string; held: Decimal }> = [];
  let held = new Exact(0);
  for (const t of withUnbookedStockDividends(sorted, dividends)) {
    const shares = Number(t.shares) || 0;
    if (t.type === "buy") held = held.plus(shares);
    else if (t.type === "sell") held = held.minus(shares);
    const last = out.at(-1);
    if (last?.date === String(t.date)) last.held = held;
    else out.push({ date: String(t.date), held });
  }
  return out;
}

/** date 當天收盤的持股，和持股頁的算法相同。 */
export function getSharesAtClose(userId: string, stockId: string, date: string): number {
  return closings(listStockTrades(userId, stockId, date), []).at(-1)?.held.toNumber() ?? 0;
}

/** 一次變更。新增的列用資料表的欄位名稱，要有 stock_id。股利改掉時，舊的放 removed，新的放 added。 */
export interface HoldingChanges {
  removedTrades?: string[];
  addedTrades?: Row[];
  removedDividends?: string[];
  addedDividends?: Row[];
}

/** 變更後變得更糟的第一天，shares 是那天收盤的持股。 */
export interface WorsenedHolding {
  date: string;
  shares: number;
}

/**
 * 找出變更後第一個「收盤持股是負的，而且比變更前更少」的日子，沒有時是 null。
 *
 * 新增、修改、刪除交易與股利都用這個規則：
 * - 持股和持股頁相同，包含只有股利紀錄、沒有買進的配股。
 * - 只看每天收盤，同一天的買賣可以相抵，和先進先出一致，不看輸入的先後。
 * - 逐日比較，之後的買進不能掩蓋中途的負持股。
 * - 原本就是負的日子只要沒有更糟就放行，舊帳才能一筆一筆慢慢修好。
 */
export function findWorsenedHolding(userId: string, stockIds: string[], changes: HoldingChanges): WorsenedHolding | null {
  const ids = JSON.stringify(stockIds);
  const trades = queryAll(
    `SELECT id, stock_id, date, type, shares, price, note, linked_dividend_id FROM stock_transactions
     WHERE user_id = ? AND stock_id IN (SELECT jsonb_array_elements_text(?::jsonb)) ORDER BY date, id`,
    [userId, ids],
  ) as Row[];
  const dividends = queryAll(
    `SELECT id, stock_id, date, stock_dividend_shares FROM stock_dividends
     WHERE user_id = ? AND stock_id IN (SELECT jsonb_array_elements_text(?::jsonb)) AND stock_dividend_shares > 0 ORDER BY date, id`,
    [userId, ids],
  ) as Row[];
  const apply = (rows: Row[], removed: string[] = [], added: Row[] = []) => {
    const gone = new Set(removed);
    return [...rows.filter((row) => !gone.has(String(row.id))), ...added];
  };
  const after = {
    trades: apply(trades, changes.removedTrades, changes.addedTrades),
    dividends: apply(dividends, changes.removedDividends, changes.addedDividends),
  };
  let worst: WorsenedHolding | null = null;
  for (const stockId of [...new Set(stockIds)].sort()) {
    const own = (rows: Row[]) => rows.filter((row) => row.stock_id === stockId);
    const old = closings(own(trades), own(dividends));
    const next = closings(own(after.trades), own(after.dividends));
    const was = new Map(old.map((day) => [day.date, day.held]));
    const now = new Map(next.map((day) => [day.date, day.held]));
    let [before, held] = [new Exact(0), new Exact(0)];
    for (const date of [...new Set([...was.keys(), ...now.keys()])].sort()) {
      before = was.get(date) ?? before;
      held = now.get(date) ?? held;
      if (held.lt(0) && held.lt(before)) {
        if (!worst || date < worst.date) worst = { date, shares: held.toNumber() };
        break;
      }
    }
  }
  return worst;
}
