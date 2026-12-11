// app/api/v1/ledgers/route.ts — 公開 API 帳本清單（任一有效 Token）
// 回傳 Token 所屬使用者可存取的帳本與角色，供整合方選擇 ledgerId；
// 只含帳本名稱／角色等探索資訊，不含財務資料，故不需特定 scope。
// 欄位比照站內 GET /api/ledgers（不回 ownerUserId 以外之敏感資訊）。
import { NextRequest, NextResponse } from 'next/server';
import { queryAll } from '../../../../lib/db';
import { ensurePersonalLedger } from '../../../../lib/ledgerContext';
import { requireApiToken, jsonNoStore } from '../../../../lib/apiTokenRequestAuth';

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, null);
  if (auth instanceof NextResponse) return auth;

  ensurePersonalLedger(auth.userId);
  const rows = queryAll(
    `SELECT l.id, l.name, l.is_shared, l.created_at, m.role,
            (SELECT COUNT(*) FROM ledger_members members WHERE members.ledger_id = l.id) AS member_count
     FROM financial_ledgers l
     JOIN ledger_members m ON m.ledger_id = l.id
     WHERE m.user_id = ?
     ORDER BY l.is_shared DESC, l.created_at DESC, l.id`,
    [auth.userId],
  );
  return jsonNoStore({
    ledgers: rows.map((row) => ({
      id: String(row.id),
      name: String(row.name || ''),
      isShared: Number(row.is_shared) === 1,
      isPersonal: Number(row.is_shared) !== 1,
      role: String(row.role),
      memberCount: Number(row.member_count) || 0,
      createdAt: Number(row.created_at) || 0,
    })),
  });
}
