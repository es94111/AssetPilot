import { getDB, queryAll, queryOne } from "./db";
import { FROM_DIVIDEND_SQL, hasValidDayTradeCoverageAfterChanges } from "./stockHelpers";
import { findWorsenedHolding } from "./stockHoldings";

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
    `SELECT id, stock_id, ${FROM_DIVIDEND_SQL} AS from_dividend FROM stock_transactions st
     WHERE user_id = ? AND id IN (SELECT jsonb_array_elements_text(?::jsonb))
     ORDER BY id FOR UPDATE`,
    [userId, JSON.stringify(ids)],
  );
  if (!targets.length) return { deleted: 0 };
  if (targets.some((row) => row.from_dividend)) {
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
  const conflict = findWorsenedHolding(userId, stockIds, { removedTrades: ownedIds });
  if (conflict) return { error: `刪除會造成 ${conflict.date} 持有量為負` };

  const db = getDB();
  db.run(
    "DELETE FROM stock_transactions WHERE user_id = ? AND id IN (SELECT jsonb_array_elements_text(?::jsonb))",
    [userId, JSON.stringify(ownedIds)],
  );
  return { deleted: db.getRowsModified() };
}
