// app/api/v1/budgets/route.ts — 公開 API 預算唯讀清單（需 transactions:read）
// Scope 決策：無 budgets 專屬 scope，預算為交易彙總，沿用 transactions:read。
// 與站內 GET /api/budgets 共用 lib/budgetQuery.ts（含 used 口徑與帳本隔離）。
import { NextRequest, NextResponse } from 'next/server';
import { resolveLedgerScope } from '../../../../lib/ledgerScope';
import { listBudgets } from '../../../../lib/budgetQuery';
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

  const yearMonth = new URL(request.url).searchParams.get('yearMonth') || '';
  if (yearMonth && !/^\d{4}-(0[1-9]|1[0-2])$/.test(yearMonth)) {
    return jsonNoStore(
      { error: '月份格式無效（需為 YYYY-MM）', code: 'ValidationError', field: 'yearMonth' },
      { status: 400 },
    );
  }
  return jsonNoStore({ budgets: listBudgets(scope.dataOwnerId, yearMonth) });
}
