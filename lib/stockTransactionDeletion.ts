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

  // Remove the whole set before grouping. Keep shares as PostgreSQL NUMERIC:
  // a later purchase must not mask an earlier negative closing position.
  const stockIds = [...new Set(targets.map((row) => String(row.stock_id)))];
  const removed = JSON.stringify(ownedIds);
  const conflict = queryOne(
    `WITH daily AS (
       SELECT stock_id, date, SUM(CASE WHEN type = 'buy' THEN shares ELSE -shares END) AS delta
       FROM stock_transactions
       WHERE user_id = ?
         AND stock_id IN (SELECT jsonb_array_elements_text(?::jsonb))
         AND id NOT IN (SELECT jsonb_array_elements_text(?::jsonb))
       GROUP BY stock_id, date
     ), holdings AS (
       SELECT date, SUM(delta) OVER (PARTITION BY stock_id ORDER BY date) AS balance FROM daily
     )
     SELECT date FROM holdings WHERE balance < 0 ORDER BY date LIMIT 1`,
    [userId, JSON.stringify(stockIds), removed],
  );
  if (conflict) return { error: `刪除會造成 ${conflict.date} 持有量為負` };

  const db = getDB();
  db.run(
    "DELETE FROM stock_transactions WHERE user_id = ? AND id IN (SELECT jsonb_array_elements_text(?::jsonb))",
    [userId, removed],
  );
  return { deleted: db.getRowsModified() };
}
