import { withLedgerWriteAudit } from '../../../lib/ledgerContext';
import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../lib/apiHelpers';
import { queryAll } from '../../../lib/db';
import { createCategory } from '../../../lib/categoryWriteCore';

interface CategoryRow {
  id: string;
  user_id: string;
  name: string;
  type: string;
  color: string;
  is_default: number | null;
  sort_order: number;
  parent_id: string | null;
}

function asRows<T>(rows: Array<Record<string, string | number | null>>): T[] {
  return rows as unknown as T[];
}

export async function GET(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const rows = asRows<CategoryRow>(queryAll(
    'SELECT id, user_id, name, type, color, is_default, sort_order, parent_id FROM categories WHERE user_id = ? ORDER BY sort_order',
    [auth.userId]
  ));
  return NextResponse.json(rows.map(r => ({
    id: r.id,
    name: r.name,
    type: r.type,
    color: r.color,
    isDefault: !!r.is_default,
    sortOrder: r.sort_order,
    parentId: r.parent_id || '',
  })));
}

async function handlePOST(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  // 與公開 API POST /api/v1/categories 共用驗證核心（lib/categoryWriteCore.ts）。
  const result = createCategory(auth.userId, body || {});
  if (!result.ok) return NextResponse.json(result.body, { status: result.status });
  return NextResponse.json({ id: result.category.id });
}

export const POST = withLedgerWriteAudit(handlePOST);
