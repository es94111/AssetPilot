import { withLedgerWriteAudit } from '../../../../lib/ledgerContext';
import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../../lib/apiHelpers';
import { getCategory, updateCategory, deleteCategory } from '../../../../lib/categoryWriteCore';

type RouteContext = { params: Promise<{ id: string }> };

export async function GET(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const category = getCategory(auth.userId, id);
  if (!category) {
    return NextResponse.json({ error: '分類不存在或無權限', code: 'NotFound' }, { status: 404 });
  }

  return NextResponse.json({ ...category, parentId: category.parentId || '' });
}

async function handlePUT(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const body = await request.json().catch(() => ({}));
  // 與公開 API PATCH /api/v1/categories/{id} 共用驗證核心；站內 PUT 維持全欄位語意。
  const result = updateCategory(auth.userId, id, body || {});
  if (!result.ok) return NextResponse.json(result.body, { status: result.status });
  return NextResponse.json({ ok: true, id });
}

async function handleDELETE(request: NextRequest, { params }: RouteContext) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const result = deleteCategory(auth.userId, id);
  if (!result.ok) return NextResponse.json(result.body, { status: result.status });
  return NextResponse.json({ ok: true, deletedIds: result.deletedIds });
}

export const PUT = withLedgerWriteAudit(handlePUT);
export const DELETE = withLedgerWriteAudit(handleDELETE);
