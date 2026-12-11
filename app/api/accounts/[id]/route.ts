import { withLedgerWriteAudit } from '../../../../lib/ledgerContext';
import { NextRequest, NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { queryAll, queryOne } from "../../../../lib/db";
import {
  normalizeCurrency,
  normalizeAccountIcon,
  categoryFromAccountType,
  normalizeStatementClosingDay,
} from "../../../../lib/accountHelpers";
import { ownsResource } from "../../../../lib/resourceHelpers";
import {
  updateAccount,
  deleteAccount,
  type UpdateAccountRequest,
} from "../../../../lib/accountWriteCore";

type RouteContext = { params: Promise<{ id: string }> };

interface AccountRow {
  id: string;
  user_id: string;
  name: string;
  category: string | null;
  account_type: string;
  initial_balance: number;
  currency: string | null;
  icon: string | null;
  exclude_from_total: number | null;
  linked_bank_id: string | null;
  overseas_fee_rate: number | null;
  statement_closing_day: number | null;
  is_active: number | null;
  updated_at: string | number | null;
}

interface AccountTransactionRow {
  type: string;
  amount: number;
  currency: string | null;
  original_amount: number | null;
}



function asRows<T>(rows: Array<Record<string, string | number | null>>): T[] {
  // SAFETY: each caller supplies a SELECT list whose shape is represented by T;
  // the database adapter intentionally exposes scalar records generically.
  return rows as unknown as T[];
}

function asRow<T>(
  row: Record<string, string | number | null> | null,
): T | null {
  // SAFETY: the generic is tied to the fixed SELECT list at each call site.
  return row as unknown as T | null;
}

function getOwnedAccount(id: string, userId: string): AccountRow | null {
  return ownsResource("accounts", "id", id, userId) as AccountRow | null;
}


export async function GET(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const a = getOwnedAccount(id, auth.userId);
  if (!a) return NextResponse.json({ error: "NotFound" }, { status: 404 });

  const accountCurrency = normalizeCurrency(a.currency);
  const txs = asRows<AccountTransactionRow>(
    queryAll(
      "SELECT type, amount, currency, original_amount FROM transactions WHERE account_id = ? AND user_id = ?",
      [a.id, auth.userId],
    ),
  );
  let balance = Number(a.initial_balance) || 0;
  txs.forEach((t) => {
    const v =
      Number(t.original_amount) > 0
        ? Number(t.original_amount)
        : Number(t.amount) || 0;
    if (t.type === "income" || t.type === "transfer_in") balance += v;
    else if (t.type === "expense" || t.type === "transfer_out") balance -= v;
  });
  const referenceCount =
    Number(
      asRow<{ c: number }>(
        queryOne(
          "SELECT COUNT(*) AS c FROM transactions WHERE (account_id = ? OR transfer_to_account_id = ?) AND user_id = ?",
          [a.id, a.id, auth.userId],
        ),
      )?.c,
    ) || 0;

  return NextResponse.json({
    id: a.id,
    name: a.name,
    category: a.category || categoryFromAccountType(a.account_type),
    accountType: a.account_type,
    initialBalance: a.initial_balance,
    currency: accountCurrency,
    icon: normalizeAccountIcon(a.icon),
    excludeFromTotal: a.exclude_from_total === 1,
    linkedBankId: a.linked_bank_id || null,
    overseasFeeRate: a.overseas_fee_rate ?? null,
    statementClosingDay:
      (a.category || categoryFromAccountType(a.account_type)) === "credit_card"
        ? normalizeStatementClosingDay(a.statement_closing_day)
        : null,
    isActive: a.is_active !== 0,
    currentBalance: Math.round(balance),
    referenceCount,
    updatedAt: Number(a.updated_at) || 0,
  });
}

async function handleUpdate(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const body = (await request.json().catch(() => ({}))) as UpdateAccountRequest;
  // 與公開 API PATCH /api/v1/accounts/{id} 共用驗證核心（lib/accountWriteCore.ts）。
  const result = updateAccount(auth.userId, id, body || {});
  if (!result.ok) return NextResponse.json(result.body, { status: result.status });
  return NextResponse.json({ ok: true, updatedAt: result.account.updatedAt });
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const body = (await request.json().catch(() => ({}))) as UpdateAccountRequest;
  let searchParams: URLSearchParams;
  try {
    searchParams = new URL(request.url).searchParams;
  } catch {
    return NextResponse.json(
      { error: "請求 URL 無效", code: "ValidationError" },
      { status: 400 },
    );
  }
  const expectedUpdatedAt =
    body?.expectedUpdatedAt ??
    body?.expected_updated_at ??
    searchParams.get("expected_updated_at");
  const result = deleteAccount(auth.userId, id, expectedUpdatedAt);
  if (!result.ok) return NextResponse.json(result.body, { status: result.status });
  return NextResponse.json({ ok: true });
}

export const PUT = withLedgerWriteAudit(handleUpdate);
export const PATCH = withLedgerWriteAudit(handleUpdate);
export const DELETE = withLedgerWriteAudit(handleDELETE);
