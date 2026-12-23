// @ts-nocheck
import { withLedgerWriteAudit } from "../../../../lib/ledgerContext";
import { NextResponse } from 'next/server';
import { requireAuth } from '../../../../lib/apiHelpers';
import { getDB, queryAll, queryOne, saveDB } from '../../../../lib/db';

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const stocks = queryAll('SELECT * FROM stocks WHERE user_id = ?', [auth.userId]);
  const db = getDB();
  let deleted = 0;

  stocks.forEach(s => {
    const hasTx = queryOne(
      'SELECT id FROM stock_transactions WHERE stock_id = ? AND user_id = ? LIMIT 1',
      [s.id, auth.userId]
    );
    const hasDiv = queryOne(
      'SELECT id FROM stock_dividends WHERE stock_id = ? AND user_id = ? LIMIT 1',
      [s.id, auth.userId]
    );
    // 剛設定好、還沒到第一期的定期定額沒有交易，刪掉股票會連同計畫一起刪除。
    const hasPlan = queryOne(
      'SELECT id FROM stock_recurring WHERE stock_id = ? AND user_id = ? AND is_active = 1 LIMIT 1',
      [s.id, auth.userId]
    );
    if (!hasTx && !hasDiv && !hasPlan) {
      db.run('DELETE FROM stocks WHERE id = ? AND user_id = ?', [s.id, auth.userId]);
      deleted++;
    }
  });

  if (deleted > 0) saveDB();

  return NextResponse.json({ deleted });
}

export const POST = withLedgerWriteAudit(handlePOST);
