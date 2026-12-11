// app/api/v1/stats/summary/route.ts — 公開 API 統計摘要（需 transactions:read）
// 命名比照站內 dashboard/reports 統計核心：期間參數 from/to（YYYY-MM-DD，
// 省略時為當月，與站內報表一致），收支總額與分類彙總沿用
// lib/dashboardHelpers.ts 的 getTransactionsSummary（排除 exclude_from_stats、
// TWD 等值金額），不另行重算口徑。
import { NextRequest, NextResponse } from 'next/server';
import { resolveLedgerScope } from '../../../../../lib/ledgerScope';
import {
  getTransactionsSummary,
  InvalidDateRangeError,
} from '../../../../../lib/dashboardHelpers';
import { isValidIsoDate } from '../../../../../lib/userTime';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
  ledgerScopeError,
} from '../../../../../lib/apiTokenRequestAuth';

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, 'transactions:read');
  if (auth instanceof NextResponse) return auth;

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request),
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const { searchParams } = new URL(request.url);
  const from = searchParams.get('from') || '';
  const to = searchParams.get('to') || '';
  for (const [field, value] of [
    ['from', from],
    ['to', to],
  ] as const) {
    if (value && !isValidIsoDate(value)) {
      return jsonNoStore(
        { error: '日期格式無效（需為 YYYY-MM-DD）', code: 'ValidationError', field },
        { status: 400 },
      );
    }
  }

  // 時區：共享帳本用帳本時區；個人帳本的 financial_ledgers.timezone 為預設值，
  // 須讓 getTransactionsSummary 回退查詢 users.timezone（與站內報表一致）。
  const timezone = scope.isShared ? scope.timezone : undefined;
  try {
    const income = getTransactionsSummary(
      scope.dataOwnerId,
      { type: 'income', from, to },
      timezone,
    );
    const expense = getTransactionsSummary(
      scope.dataOwnerId,
      { type: 'expense', from, to },
      timezone,
    );
    return jsonNoStore({
      periodStart: expense.periodStart,
      periodEnd: expense.periodEnd,
      income: {
        total: income.total,
        categoryBreakdown: income.categoryBreakdown,
      },
      expense: {
        total: expense.total,
        categoryBreakdown: expense.categoryBreakdown,
      },
      netTotal: income.total - expense.total,
    });
  } catch (e) {
    if (e instanceof InvalidDateRangeError) {
      return jsonNoStore(
        { error: e.message, code: 'ValidationError', field: 'from' },
        { status: 400 },
      );
    }
    throw e;
  }
}
