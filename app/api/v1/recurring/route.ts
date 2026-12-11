// app/api/v1/recurring/route.ts — 公開 API 固定收支唯讀清單（需 transactions:read）
// Scope 決策：無 recurring 專屬 scope，固定收支為交易排程，沿用 transactions:read。
// 與站內 GET /api/recurring 共用 lib/recurringQuery.ts（含 nextDate 與帳本隔離）。
import { NextRequest, NextResponse } from 'next/server';
import { resolveLedgerScope } from '../../../../lib/ledgerScope';
import { listRecurring } from '../../../../lib/recurringQuery';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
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

  return jsonNoStore({ recurring: listRecurring(scope.dataOwnerId) });
}
