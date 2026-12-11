import { withLedgerWriteAudit } from '../../../lib/ledgerContext';
import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../lib/apiHelpers';
import { getDB, queryOne, saveDB } from '../../../lib/db';
import { uid } from '../../../lib/userDefaults';
import { listBudgets } from '../../../lib/budgetQuery';

interface CreateBudgetRequest {
  categoryId?: string | null;
  amount?: number;
  yearMonth?: string;
}

export async function GET(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  const yearMonth = searchParams.get('yearMonth') || '';
  // 與公開 API GET /api/v1/budgets 共用查詢核心（lib/budgetQuery.ts）。
  return NextResponse.json(listBudgets(auth.userId, yearMonth));
}

async function handlePOST(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({})) as CreateBudgetRequest;
  const { categoryId, amount, yearMonth } = body;
  const budgetAmount = Number(amount);

  if (!Number.isInteger(budgetAmount) || budgetAmount < 1) {
    return NextResponse.json({ error: '預算金額必須為正整數', code: 'ValidationError', field: 'amount' }, { status: 400 });
  }
  if (!yearMonth || !/^\d{4}-(0[1-9]|1[0-2])$/.test(String(yearMonth))) {
    return NextResponse.json({ error: '月份格式無效（需為 YYYY-MM）', code: 'ValidationError', field: 'yearMonth' }, { status: 400 });
  }

  const catId = categoryId || null;
  if (catId) {
    const cat = queryOne('SELECT id FROM categories WHERE id = ? AND user_id = ?', [catId, auth.userId]);
    if (!cat) return NextResponse.json({ error: '分類不存在或無權限', code: 'ValidationError', field: 'categoryId' }, { status: 400 });
  }

  const existing = queryOne('SELECT id FROM budgets WHERE user_id = ? AND year_month = ? AND category_id IS ?', [auth.userId, yearMonth, catId]);
  if (existing) {
    return NextResponse.json({ error: '該月份此分類已存在預算，請改為編輯既有預算', code: 'Conflict' }, { status: 409 });
  }

  const now = Date.now();
  const id = uid();
  getDB().run(
    'INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES (?,?,?,?,?,?,?)',
    [id, auth.userId, catId, budgetAmount, yearMonth, now, now]
  );
  saveDB();
  return NextResponse.json({ ok: true, id });
}

export const POST = withLedgerWriteAudit(handlePOST);
