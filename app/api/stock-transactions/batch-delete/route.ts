// @ts-nocheck
import { withLedgerWriteAudit } from "../../../../lib/ledgerContext";
import { NextResponse } from 'next/server';
import { requireAuth } from '../../../../lib/apiHelpers';
import { deleteStockTransactions } from '../../../../lib/stockTransactionDeletion';

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  const { ids } = body;
  if (!ids || !Array.isArray(ids) || ids.length === 0) {
    return NextResponse.json({ error: '請選擇要刪除的紀錄' }, { status: 400 });
  }

  const result = deleteStockTransactions(auth.userId, ids, 'batch');
  return NextResponse.json(result, { status: 'error' in result ? 400 : 200 });
}

export const POST = withLedgerWriteAudit(handlePOST);
