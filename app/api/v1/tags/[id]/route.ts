// app/api/v1/tags/[id]/route.ts — 公開 API 標籤更新／刪除（需 transactions:write）
// 與站內 PATCH/DELETE /api/tags/{id} 共用 lib/transactionTags.ts：
// 刪除僅移除交易關聯，不影響交易本身，回傳被移除的關聯數 unlinked。
import { NextRequest, NextResponse } from 'next/server';
import { saveDB } from '../../../../../lib/db';
import { resolveLedgerScope, withTokenLedgerAudit } from '../../../../../lib/ledgerScope';
import { deleteTag, updateTag, TagError } from '../../../../../lib/transactionTags';
import { isValidTagColor, validateTagName } from '../../../../../lib/transactionTagRules';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
  readJsonBody,
  ledgerScopeError,
} from '../../../../../lib/apiTokenRequestAuth';

type RouteContext = { params: Promise<{ id: string }> };

function tagError(e: unknown): NextResponse {
  if (e instanceof TagError) {
    return jsonNoStore({ error: e.message, code: e.code }, { status: e.status });
  }
  throw e;
}

async function handlePATCH(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'transactions:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<{
    name?: unknown;
    color?: unknown;
    isActive?: unknown;
    ledgerId?: unknown;
  }>(request);
  if (!parsed.ok) return parsed.response;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const patch: { name?: string; color?: string; isActive?: boolean } = {};
  if (parsed.body.name !== undefined) {
    const v = validateTagName(parsed.body.name);
    if (!v.ok) {
      return jsonNoStore(
        { error: v.error, code: 'ValidationError', field: 'name' },
        { status: 400 },
      );
    }
    patch.name = v.name;
  }
  if (parsed.body.color !== undefined) {
    if (!isValidTagColor(parsed.body.color)) {
      return jsonNoStore(
        { error: '顏色格式不正確', code: 'ValidationError', field: 'color' },
        { status: 400 },
      );
    }
    patch.color = parsed.body.color;
  }
  if (parsed.body.isActive !== undefined) patch.isActive = !!parsed.body.isActive;

  const { id } = await params;
  try {
    const tag = updateTag(scope.dataOwnerId, id, patch);
    saveDB();
    return jsonNoStore({ tag });
  } catch (e) {
    return tagError(e);
  }
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'transactions:write');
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
  try {
    const unlinked = deleteTag(scope.dataOwnerId, id);
    saveDB();
    return jsonNoStore({ ok: true, unlinked });
  } catch (e) {
    return tagError(e);
  }
}

export const PATCH = withTokenLedgerAudit(handlePATCH);
export const DELETE = withTokenLedgerAudit(handleDELETE);
