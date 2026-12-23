// app/api/v1/categories/[id]/route.ts — 公開 API 分類更新／刪除（需 categories:write）
// 與站內 PUT/DELETE /api/categories/{id} 共用 lib/categoryWriteCore.ts；
// PATCH 為部分更新（未提供欄位沿用現值），刪除時自身或子分類已有交易則拒絕。
import { NextRequest, NextResponse } from 'next/server';
import { resolveLedgerScope, withTokenLedgerAudit } from '../../../../../lib/ledgerScope';
import {
  updateCategory,
  deleteCategory,
  type CategoryWriteRequest,
} from '../../../../../lib/categoryWriteCore';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
  readJsonBody,
  ledgerScopeError,
} from '../../../../../lib/apiTokenRequestAuth';

type RouteContext = { params: Promise<{ id: string }> };

async function handlePATCH(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'categories:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<CategoryWriteRequest & { ledgerId?: unknown }>(request);
  if (!parsed.ok) return parsed.response;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  const result = updateCategory(scope.dataOwnerId, id, parsed.body, { partial: true });
  if (!result.ok) return jsonNoStore(result.body, { status: result.status });
  return jsonNoStore({ category: result.category });
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'categories:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<{ ledgerId?: unknown }>(request);
  if (!parsed.ok) return parsed.response;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { id } = await params;
  const result = deleteCategory(scope.dataOwnerId, id);
  if (!result.ok) return jsonNoStore(result.body, { status: result.status });
  return jsonNoStore({ ok: true, deletedIds: result.deletedIds });
}

export const PATCH = withTokenLedgerAudit(handlePATCH);
export const DELETE = withTokenLedgerAudit(handleDELETE);
