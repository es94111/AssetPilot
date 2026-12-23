import { withLedgerWriteAudit } from '../../../../lib/ledgerContext';
import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../../lib/apiHelpers';
import { queryOne } from '../../../../lib/db';
import { normalizeCurrency } from '../../../../lib/accountHelpers';
import { listTransactionAttachments } from '../../../../lib/transactionAttachments';
import { ledgerFileUrl } from '../../../../lib/ledgerPolicy';
import { getTagsForTransactions } from '../../../../lib/transactionTags';
import {
  deleteTransactionCore,
  getOwnedTransaction,
  updateTransactionCore,
  type UpdateTransactionRequest,
} from '../../../../lib/transactionMutationCore';

type RouteContext = { params: Promise<{ txId: string }> };

interface DeleteTransactionRequest {
  expectedUpdatedAt?: number | string | null;
  expected_updated_at?: number | string | null;
}

function asRow<T>(row: Record<string, string | number | null> | null): T | null {
  return row as unknown as T | null;
}

export async function GET(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { txId } = await params;
  const t = getOwnedTransaction(txId, auth.userId);
  if (!t) return NextResponse.json({ error: 'NotFound' }, { status: 404 });

  let sourceRecurringName: string | null = null;
  if (t.source_recurring_id) {
    const r = asRow<{ source_recurring_name: string | null }>(queryOne(
      "SELECT COALESCE(NULLIF(note, ''), '（未命名配方）') AS source_recurring_name FROM recurring WHERE id = ? AND user_id = ?",
      [t.source_recurring_id, auth.userId]
    ));
    sourceRecurringName = r ? r.source_recurring_name : null;
  }

  return NextResponse.json({
    id: t.id,
    accountId: t.account_id,
    toAccountId: t.transfer_to_account_id || null,
    type: t.type,
    amount: t.amount,
    currency: normalizeCurrency(t.currency),
    originalAmount: t.original_amount,
    fxRate: t.fx_rate,
    fxFee: t.fx_fee,
    twdAmount: Number(t.twd_amount) || t.amount, // 舊版匯入的 twd_amount 可能是 0
    date: t.date,
    categoryId: t.category_id,
    note: t.note || '',
    excludeFromStats: t.exclude_from_stats === 1,
    isFxFee: t.is_fx_fee === 1,
    linkedId: t.linked_id || '',
    sourceRecurringId: t.source_recurring_id || null,
    sourceRecurringName,
    scheduledDate: t.scheduled_date || null,
    createdAt: t.created_at,
    updatedAt: Number(t.updated_at) || 0,
    tags: getTagsForTransactions(auth.userId, [txId]).get(txId) || [],
    attachments: listTransactionAttachments(auth.userId, txId).map((item) => ({
      id: item.id,
      filename: item.filename,
      mimeType: item.mime_type,
      byteSize: Number(item.byte_size) || 0,
      storage: item.storage,
      createdAt: Number(item.created_at) || 0,
      url: ledgerFileUrl(`/api/transactions/${txId}/attachments/${item.id}/file`, auth.ledgerId),
    })),
  });
}

async function handlePUT(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;
  const { txId } = await params;
  const body = await request.json().catch(() => ({})) as UpdateTransactionRequest;
  const result = updateTransactionCore({ userId: auth.userId, txId, body });
  return NextResponse.json(result.body, { status: result.status });
}

async function handlePATCH(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;
  const { txId } = await params;
  const body = await request.json().catch(() => ({})) as UpdateTransactionRequest;
  const result = updateTransactionCore({ userId: auth.userId, txId, body });
  return NextResponse.json(result.body, { status: result.status });
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { txId } = await params;
  let expectedUpdatedAt: number | string | null | undefined;
  try {
    const body = await request.json().catch(() => ({})) as DeleteTransactionRequest;
    expectedUpdatedAt = body?.expectedUpdatedAt ?? body?.expected_updated_at;
  } catch {
    const { searchParams } = new URL(request.url);
    expectedUpdatedAt = searchParams.get('expected_updated_at');
  }

  const result = await deleteTransactionCore({ userId: auth.userId, txId, expectedUpdatedAt });
  return NextResponse.json(result.body, { status: result.status });
}

export const PUT = withLedgerWriteAudit(handlePUT);
export const PATCH = withLedgerWriteAudit(handlePATCH);
export const DELETE = withLedgerWriteAudit(handleDELETE);
