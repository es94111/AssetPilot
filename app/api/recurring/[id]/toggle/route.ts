// @ts-nocheck
import { withLedgerWriteAudit } from '../../../../../lib/ledgerContext';
import { NextResponse } from 'next/server';
import { requireAuth } from '../../../../../lib/apiHelpers';
import { getDB, queryOne, saveDB } from '../../../../../lib/db';
import { resumeRecurring } from '../../../../../lib/recurringHelpers';
import { todayInUserTz } from '../../../../../lib/userTime';

async function handlePATCH(request, { params }) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const r = queryOne('SELECT * FROM recurring WHERE id = ? AND user_id = ?', [id, auth.userId]);
  if (!r) return NextResponse.json({ error: '不存在' }, { status: 404 });

  const progress = r.is_active ? r.last_generated : resumeRecurring(r, auth.userId, todayInUserTz(auth.userTimezone));
  getDB().run('UPDATE recurring SET is_active = ?, last_generated = ?, updated_at = ? WHERE id = ? AND user_id = ?', [r.is_active ? 0 : 1, progress, Date.now(), id, auth.userId]);
  saveDB();
  return NextResponse.json({ isActive: !r.is_active });
}

export const PATCH = withLedgerWriteAudit(handlePATCH);
// 已經上架的 App 用 POST 切換，兩種都要接受。
export const POST = PATCH;
