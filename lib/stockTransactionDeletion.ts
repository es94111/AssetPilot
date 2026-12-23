import { getDB, queryAll, queryOne } from "./db";
import { hasValidDayTradeCoverageAfterChanges, isProtectedSyntheticTransaction } from "./stockHelpers";

type DeletionResult = { deleted: number } | { error: string };

// Both routes use the same owner lock as Go. Keep the entire transaction synchronous.
export function deleteStockTransactions(
  userId: string,
  ids: string[],
  mode: "single" | "batch",
): DeletionResult {
  const db = getDB();
  db.run("BEGIN");
  try {
    db.run("SELECT pg_advisory_xact_lock(hashtextextended(?, 0))", ["assetpilot:stocks:" + userId]);
    const result = deleteLocked(userId, ids, mode);
    db.run("error" in result ? "ROLLBACK" : "COMMIT");
    return result;
  } catch (error) {
    try { db.run("ROLLBACK"); } catch { /* Preserve the original error if the connection closed. */ }
    throw error;
  }
}

function deleteLocked(userId: string, ids: string[], mode: "single" | "batch"): DeletionResult {
  const targets = queryAll(
    `SELECT id, stock_id, note FROM stock_transactions
     WHERE user_id = ? AND id IN (SELECT jsonb_array_elements_text(?::jsonb))
     ORDER BY id FOR UPDATE`,
    [userId, JSON.stringify(ids)],
  );
  if (!targets.length) return { deleted: 0 };
  if (targets.some((row) => isProtectedSyntheticTransaction(row.note))) {
    return { error: mode === "single"
      ? "股利合成交易必須透過刪除對應股利紀錄連動處理，請至「股利紀錄」頁刪除"
      : "股票股利／股利再投資的合成交易必須透過刪除對應股利紀錄連動處理，請至「股利紀錄」頁刪除" };
  }
  const ownedIds = targets.map((row) => String(row.id));
  if (!hasValidDayTradeCoverageAfterChanges(userId, [], ownedIds)) {
    return { error: mode === "single"
      ? "不可刪除此交易，因為它是現股當沖賣出的必要同日買進數量"
      : "不可刪除這些交易，因為它們包含現股當沖賣出的必要同日買進數量" };
  }

  const stockIds = [...new Set(targets.map((row) => String(row.stock_id)))];
  const conflictDate = findNegativeHoldingDate(userId, stockIds, ownedIds);
  if (conflictDate) return { error: `刪除會造成 ${conflictDate} 持有量為負` };

  const db = getDB();
  db.run(
    "DELETE FROM stock_transactions WHERE user_id = ? AND id IN (SELECT jsonb_array_elements_text(?::jsonb))",
    [userId, JSON.stringify(ownedIds)],
  );
  return { deleted: db.getRowsModified() };
}

/**
 * 拿掉 removedIds、加入 added 之後，第一個收盤持股為負的日期，沒有時是空字串。
 *
 * 先排除整批再依日加總，同一天的買賣可以相抵，之後的買進也不能掩蓋中途的負持股。
 * 股數一直用 PostgreSQL 的 NUMERIC，美股零股不會有浮點數誤差。
 */
export function findNegativeHoldingDate(
  userId: string,
  stockIds: string[],
  removedIds: string[],
  added: Array<{ stockId: string; date: string; type: string; shares: number }> = [],
): string {
  const conflict = queryOne(
    `WITH trades AS (
       SELECT stock_id, date, type, shares FROM stock_transactions
       WHERE user_id = ?
         AND stock_id IN (SELECT jsonb_array_elements_text(?::jsonb))
         AND id NOT IN (SELECT jsonb_array_elements_text(?::jsonb))
       UNION ALL
       SELECT "stockId", date, type, shares
       FROM jsonb_to_recordset(?::jsonb) AS added("stockId" text, date text, type text, shares numeric)
     ), daily AS (
       SELECT stock_id, date, SUM(CASE WHEN type = 'buy' THEN shares ELSE -shares END) AS delta
       FROM trades GROUP BY stock_id, date
     ), holdings AS (
       SELECT date, SUM(delta) OVER (PARTITION BY stock_id ORDER BY date) AS balance FROM daily
     )
     SELECT date FROM holdings WHERE balance < 0 ORDER BY date LIMIT 1`,
    [userId, JSON.stringify(stockIds), JSON.stringify(removedIds), JSON.stringify(added)],
  );
  return conflict ? String(conflict.date) : "";
}
