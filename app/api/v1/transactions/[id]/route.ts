// app/api/v1/transactions/[id]/route.ts — 公開 API 單筆交易端點。
//
// GET    → 查詢單筆（需 transactions:read）
// PATCH  → 整份表單覆寫更新（需 transactions:write；與站內
//          PATCH /api/transactions/[txId] 共用 lib/transactionMutationCore
//          的欄位驗證與語意，type／date／amount 必填）
// DELETE → 硬刪除（需 transactions:write；連同連動手續費、附件與標籤連結
//          一併刪除，與站內 DELETE 相同語意）
//
// 僅限一般收支交易：轉帳腳與自動產生的手續費副交易一律回 404，
// 與 v1 清單的對外語意一致，不揭露其存在。
import { NextRequest, NextResponse } from 'next/server';
import { queryOne } from '../../../../../lib/db';
import {
  jsonNoStore,
  ledgerScopeError,
  readJsonBody,
  readRequestedLedgerId,
  requireApiToken,
} from '../../../../../lib/apiTokenRequestAuth';
import { resolveLedgerScope, withTokenLedgerAudit } from '../../../../../lib/ledgerScope';
import {
  deleteTransactionCore,
  updateTransactionCore,
  type UpdateTransactionRequest,
} from '../../../../../lib/transactionMutationCore';
import { serializeV1Transaction, type V1TransactionRow } from '../../../../../lib/v1Transactions';

type RouteContext = { params: Promise<{ id: string }> };

function notFound() {
  return jsonNoStore({ error: '找不到交易', code: 'NotFound' }, { status: 404 });
}

function validationError(error: string, field: string) {
  return jsonNoStore({ error, code: 'ValidationError', field }, { status: 400 });
}

export async function GET(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'transactions:read');
  if (auth instanceof NextResponse) return auth;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request),
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  const row = queryOne(
    `SELECT id, type, amount, currency, original_amount, twd_amount, date,
            category_id, account_id, note, exclude_from_stats, updated_at
       FROM transactions
      WHERE id = ? AND user_id = ? AND type IN ('income', 'expense')
        AND COALESCE(is_fx_fee, 0) = 0`,
    [id, scope.dataOwnerId],
  ) as unknown as V1TransactionRow | null;
  if (!row) return notFound();
  return jsonNoStore({ transaction: serializeV1Transaction(row) });
}

/** PATCH 欄位型別嚴格驗證（值域驗證由共用核心負責）。 */
function validatePatchFieldTypes(body: Record<string, unknown>): NextResponse | null {
  const stringFields = ['type', 'currency', 'date', 'categoryId', 'accountId', 'note'] as const;
  for (const field of stringFields) {
    const value = body[field];
    if (value != null && typeof value !== 'string') {
      return validationError(`${field} 格式無效`, field);
    }
  }
  const numberFields = ['amount', 'originalAmount', 'fxRate', 'fxFee', 'expectedUpdatedAt'] as const;
  for (const field of numberFields) {
    const value = body[field];
    if (value != null && typeof value !== 'number' && typeof value !== 'string') {
      return validationError(`${field} 格式無效`, field);
    }
  }
  if (body.excludeFromStats != null && typeof body.excludeFromStats !== 'boolean') {
    return validationError('excludeFromStats 必須為布林值', 'excludeFromStats');
  }
  if (body.tagIds != null &&
      (!Array.isArray(body.tagIds) || body.tagIds.some((tagId) => typeof tagId !== 'string'))) {
    return validationError('tagIds 必須為字串陣列', 'tagIds');
  }
  return null;
}

async function handlePATCH(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'transactions:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<Record<string, unknown>>(request);
  if (!parsed.ok) return parsed.response;
  const typeError = validatePatchFieldTypes(parsed.body);
  if (typeError) return typeError;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  const result = updateTransactionCore({
    userId: scope.dataOwnerId,
    txId: id,
    body: parsed.body as UpdateTransactionRequest,
    restrictToIncomeExpense: true,
  });
  if (result.status !== 200 || !result.transaction) {
    return jsonNoStore(result.body, { status: result.status });
  }
  return jsonNoStore({ transaction: result.transaction, fxFee: result.body.fxFee });
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'transactions:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<{
    expectedUpdatedAt?: unknown;
    ledgerId?: string;
  }>(request);
  if (!parsed.ok) return parsed.response;
  const bodyExpected = parsed.body.expectedUpdatedAt;
  if (bodyExpected != null && typeof bodyExpected !== 'number' && typeof bodyExpected !== 'string') {
    return validationError('expectedUpdatedAt 格式無效', 'expectedUpdatedAt');
  }

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  // 部分 HTTP 用戶端不便帶 DELETE body，亦接受 query 參數；body 優先。
  const queryExpected = new URL(request.url).searchParams.get('expectedUpdatedAt');
  const result = await deleteTransactionCore({
    userId: scope.dataOwnerId,
    txId: id,
    expectedUpdatedAt: (bodyExpected as number | string | null | undefined) ?? queryExpected ?? undefined,
    restrictToIncomeExpense: true,
  });
  if (result.status !== 200) return jsonNoStore(result.body, { status: result.status });
  return jsonNoStore({ ok: true, id });
}

export const PATCH = withTokenLedgerAudit(handlePATCH);
export const DELETE = withTokenLedgerAudit(handleDELETE);
