// @ts-nocheck
import { withLedgerWriteAudit } from "../../../../../lib/ledgerContext";
import { NextResponse } from 'next/server';
import { requireAuth } from '../../../../../lib/apiHelpers';
import { getDB, queryOne, saveDB } from '../../../../../lib/db';
import { resumeStockRecurring } from '../../../../../lib/stockRecurringHelpers';
import { todayInUserTz } from '../../../../../lib/userTime';

async function handlePATCH(request, { params }) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const r = queryOne('SELECT is_active, last_generated FROM stock_recurring WHERE id = ? AND user_id = ?', [id, auth.userId]);
  if (!r) return NextResponse.json({ error: '定期定額不存在' }, { status: 404 });

  const progress = r.is_active ? r.last_generated : resumeStockRecurring(id, auth.userId, todayInUserTz(auth.userTimezone));
  getDB().run('UPDATE stock_recurring SET is_active = ?, last_generated = ?, updated_at = ? WHERE id = ? AND user_id = ?', [r.is_active ? 0 : 1, progress, Date.now(), id, auth.userId]);
  saveDB();
  return NextResponse.json({ isActive: !r.is_active });
}

export const PATCH = withLedgerWriteAudit(handlePATCH);
