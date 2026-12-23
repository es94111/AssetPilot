// app/api/v1/tags/route.ts — 公開 API 標籤清單／新增
// Scope 決策：既有 scope 設計無 tags 專屬 scope，標籤隸屬交易，
// 讀取用 transactions:read、寫入用 transactions:write（不新增未核准 scope）。
// 與站內 /api/tags 共用 lib/transactionTags.ts 語意（名稱唯一、顏色驗證）。
import { NextRequest, NextResponse } from 'next/server';
import { saveDB } from '../../../../lib/db';
import { resolveLedgerScope, withTokenLedgerAudit } from '../../../../lib/ledgerScope';
import { createTag, listTags, TagError } from '../../../../lib/transactionTags';
import {
  TAG_DEFAULT_COLOR,
  isValidTagColor,
  validateTagName,
} from '../../../../lib/transactionTagRules';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
  readJsonBody,
  ledgerScopeError,
} from '../../../../lib/apiTokenRequestAuth';

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, 'transactions:read');
  if (auth instanceof NextResponse) return auth;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request),
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  return jsonNoStore({ tags: listTags(scope.dataOwnerId) });
}

async function handlePOST(request: NextRequest) {
  const auth = requireApiToken(request, 'transactions:write');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<{ name?: unknown; color?: unknown; ledgerId?: unknown }>(
    request,
  );
  if (!parsed.ok) return parsed.response;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, parsed.body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const v = validateTagName(parsed.body.name);
  if (!v.ok) {
    return jsonNoStore(
      { error: v.error, code: 'ValidationError', field: 'name' },
      { status: 400 },
    );
  }
  const color =
    parsed.body.color == null || parsed.body.color === ''
      ? TAG_DEFAULT_COLOR
      : parsed.body.color;
  if (!isValidTagColor(color)) {
    return jsonNoStore(
      { error: '顏色格式不正確', code: 'ValidationError', field: 'color' },
      { status: 400 },
    );
  }
  try {
    const tag = createTag(scope.dataOwnerId, v.name, color);
    saveDB();
    return jsonNoStore({ tag }, { status: 201 });
  } catch (e) {
    if (e instanceof TagError) {
      return jsonNoStore({ error: e.message, code: e.code }, { status: e.status });
    }
    throw e;
  }
}

export const POST = withTokenLedgerAudit(handlePOST);
