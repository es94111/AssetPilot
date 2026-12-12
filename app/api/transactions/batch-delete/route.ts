import { withLedgerWriteAudit } from '../../../../lib/ledgerContext';
import { NextRequest, NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { getDB, queryOne, saveDB } from "../../../../lib/db";
import { lockInvoiceTransactionDeletion } from "../../../../lib/invoiceStore";
import { deleteTransactionAttachments } from "../../../../lib/transactionAttachments";
import { TRANSACTION_BATCH_LIMIT } from '../../../../lib/transactionEditRules';

interface BatchDeleteTransactionsRequest {
  ids?: string[];
  expected_updated_at?: Record<string, number | string | null>;
}

interface BatchDeleteTransactionRow {
  id: string;
  user_id: string;
  linked_id: string | null;
  updated_at: number | string | null;
}

function asRow<T>(
  row: Record<string, string | number | null> | null,
): T | null {
  // SAFETY: callers provide the SELECT column shape through the generic type;
  // the adapter intentionally exposes rows as a string/number/null record.
  return row as unknown as T | null;
}

async function handlePOST(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = (await request
    .json()
    .catch(() => ({}))) as BatchDeleteTransactionsRequest;
  const { ids, expected_updated_at: expectedMap } = body || {};
  if (!Array.isArray(ids) || ids.length === 0) {
    return NextResponse.json({ error: "未選擇任何交易" }, { status: 400 });
  }
  if (ids.length > TRANSACTION_BATCH_LIMIT) {
    return NextResponse.json(
      { error: `單次最多 ${TRANSACTION_BATCH_LIMIT} 筆`, code: "BatchTooLarge" },
      { status: 400 },
    );
  }

  const rows = ids.map((id) =>
    asRow<BatchDeleteTransactionRow>(
      queryOne(
        "SELECT id, user_id, linked_id, updated_at FROM transactions WHERE id = ? AND user_id = ?",
        [id, auth.userId],
      ),
    ),
  );
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    if (!row)
      return NextResponse.json(
        { error: "NotFound", missingId: ids[i] },
        { status: 404 },
      );
    const expectedRaw = expectedMap?.[ids[i]];
    if (expectedRaw != null) {
      const expected = Number(expectedRaw);
      if (Number(row.updated_at) !== expected) {
        return NextResponse.json(
          {
            error: "OptimisticLockConflict",
            conflictId: ids[i],
            serverUpdatedAt: Number(row.updated_at),
            message: "此筆已被其他裝置修改，請重新整理後再操作",
          },
          { status: 409 },
        );
      }
    }
  }

  const all = new Set(ids);
  rows.forEach((r) => {
    if (r?.linked_id) all.add(r.linked_id);
  });
  // Storage cleanup is asynchronous; complete it before opening the synchronous
  // PostgreSQL transaction so another request cannot borrow its connection.
  try {
    await deleteTransactionAttachments(auth.userId, [...all]);
  } catch (e) {
    return NextResponse.json(
      {
        error: "附件刪除失敗",
        message: String(e instanceof Error ? e.message : e),
      },
      { status: 500 },
    );
  }

  const db = getDB();
  try {
    db.run("BEGIN");
    lockInvoiceTransactionDeletion(auth.userId, [...all]);
    [...all].forEach((id) =>
      db.run("DELETE FROM transaction_tag_links WHERE transaction_id = ? AND user_id = ?", [id, auth.userId]),
    );
    [...all].forEach((id) =>
      db.run("DELETE FROM transactions WHERE id = ? AND user_id = ?", [
        id,
        auth.userId,
      ]),
    );
    db.run("COMMIT");
  } catch (e) {
    try {
      db.run("ROLLBACK");
    } catch (rollbackError) {
      console.error("[batch-delete] rollback failed", rollbackError);
    }
    return NextResponse.json(
      {
        error: "批次刪除失敗",
        message: String(e instanceof Error ? e.message : e),
      },
      { status: 500 },
    );
  }
  saveDB();
  return NextResponse.json({
    affectedIds: [...all],
    affectedCount: all.size,
    deleted: all.size,
  });
}

export const POST = withLedgerWriteAudit(handlePOST);
