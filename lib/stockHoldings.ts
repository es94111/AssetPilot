// 股票交易與股利變更前的持股檢查。對應 Go 的 server/internal/stocks/holdings.go，兩邊要一起改。
import { queryOne } from "./db";

export interface HoldingChange {
  stockId: string;
  date: string;
  type: string; // buy 或 sell
  shares: number;
}

/** 變更後變得更糟的第一天，shares 是那天收盤的持股。 */
export interface WorsenedHolding {
  date: string;
  shares: number;
}

/**
 * 拿掉 removedIds、加入 added 之後，找出第一個「收盤持股是負的，而且比變更前更少」的日子，沒有時是 null。
 *
 * 新增、修改、刪除交易與股利都用這個規則：
 * - 只看每天收盤，同一天的買賣可以相抵，和先進先出一致，不看輸入的先後。
 * - 逐日比較，之後的買進不能掩蓋中途的負持股。
 * - 原本就是負的日子只要沒有更糟就放行，舊帳才能一筆一筆慢慢修好。
 *
 * 股數一直用 PostgreSQL 的 NUMERIC，美股零股不會有浮點數誤差。
 */
export function findWorsenedHolding(
  userId: string,
  stockIds: string[],
  removedIds: string[],
  added: HoldingChange[] = [],
): WorsenedHolding | null {
  const row = queryOne(
    `WITH trades AS (
       SELECT id, stock_id, date, CASE WHEN type = 'buy' THEN shares ELSE -shares END AS delta FROM stock_transactions
       WHERE user_id = ? AND stock_id IN (SELECT jsonb_array_elements_text(?::jsonb))
     ), changes AS (
       SELECT stock_id, date, delta AS old,
         CASE WHEN id IN (SELECT jsonb_array_elements_text(?::jsonb)) THEN 0 ELSE delta END AS new FROM trades
       UNION ALL
       SELECT "stockId", date, 0, CASE WHEN type = 'buy' THEN shares ELSE -shares END
       FROM jsonb_to_recordset(?::jsonb) AS added("stockId" text, date text, type text, shares numeric)
     ), holdings AS (
       SELECT stock_id, date, SUM(SUM(old)) OVER closing AS before, SUM(SUM(new)) OVER closing AS after
       FROM changes GROUP BY stock_id, date WINDOW closing AS (PARTITION BY stock_id ORDER BY date)
     )
     SELECT date, after FROM holdings WHERE after < 0 AND after < before ORDER BY date, stock_id LIMIT 1`,
    [userId, JSON.stringify(stockIds), JSON.stringify(removedIds), JSON.stringify(added)],
  );
  return row ? { date: String(row.date), shares: Number(row.after) } : null;
}
