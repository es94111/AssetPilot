// app/api/v1/accounts/[id]/route.ts — 公開 API 帳戶更新／刪除（需 accounts:write）
// 與站內 PUT/PATCH/DELETE /api/accounts/{id} 共用 lib/accountWriteCore.ts：
// 信用卡停用、幣別鎖定、刪除時交易引用保護（422 AccountInUse）與樂觀鎖
// （expectedUpdatedAt）語意一致。回應 account 為更新後欄位（不含即時餘額，
// 餘額請以 GET /api/v1/accounts 查詢）。
import { NextRequest, NextResponse } from 'next/server';
import { resolveLedgerScope, withTokenLedgerAudit } from '../../../../../lib/ledgerScope';
import {
  updateAccount,
  deleteAccount,
  type UpdateAccountRequest,
} from '../../../../../lib/accountWriteCore';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
  readJsonBody,
  ledgerScopeError,
} from '../../../../../lib/apiTokenRequestAuth';

type RouteContext = { params: Promise<{ id: string }> };

async function handlePATCH(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'accounts:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<UpdateAccountRequest & { ledgerId?: unknown }>(request);
  if (!parsed.ok) return parsed.response;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  const result = updateAccount(scope.dataOwnerId, id, parsed.body);
  if (!result.ok) return jsonNoStore(result.body, { status: result.status });
  return jsonNoStore({ account: result.account });
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'accounts:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<UpdateAccountRequest & { ledgerId?: unknown }>(request);
  if (!parsed.ok) return parsed.response;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  let expectedUpdatedAt: unknown =
    parsed.body.expectedUpdatedAt ?? parsed.body.expected_updated_at;
  if (expectedUpdatedAt == null) {
    try {
      expectedUpdatedAt = new URL(request.url).searchParams.get('expected_updated_at');
    } catch {
      expectedUpdatedAt = null;
    }
  }
  const result = deleteAccount(scope.dataOwnerId, id, expectedUpdatedAt);
  if (!result.ok) return jsonNoStore(result.body, { status: result.status });
  return jsonNoStore({ ok: true });
}

export const PATCH = withTokenLedgerAudit(handlePATCH);
export const DELETE = withTokenLedgerAudit(handleDELETE);
