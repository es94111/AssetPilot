// lib/recurringQuery.ts — 固定收支清單查詢（站內 GET /api/recurring 與
// 公開 API GET /api/v1/recurring 共用）：欄位與 nextDate 推算口徑一致。
import { queryAll } from './db';
import { getNextRecurringDate } from './recurringHelpers';

export interface RecurringSummary {
  id: string;
  type: string;
  amount: number;
  categoryId: string | null;
  accountId: string | null;
  frequency: string;
  startDate: string;
  note: string;
  isActive: boolean;
  lastGenerated: string | null;
  currency: string;
  fxRate: string;
  fxFee: number;
  excludeFromStats: boolean;
  includeInStats: boolean;
  needsAttention: boolean;
  nextDate: string | null;
  updatedAt: number | string | null;
}

type Row = Record<string, string | number | null>;

export function listRecurring(userId: string): RecurringSummary[] {
  const rows = queryAll(
    'SELECT * FROM recurring WHERE user_id = ? ORDER BY start_date DESC',
    [userId],
  ) as Row[];
  return rows.map((r) => {
    const nextDate = r.last_generated
      ? getNextRecurringDate(String(r.last_generated), String(r.frequency), String(r.start_date))
      : String(r.start_date);
    const excludeFromStats = !!r.exclude_from_stats;
    return {
      id: String(r.id),
      type: String(r.type),
      amount: Number(r.amount) || 0,
      categoryId: (r.category_id as string | null) || null,
      accountId: (r.account_id as string | null) || null,
      frequency: String(r.frequency),
      startDate: String(r.start_date),
      note: String(r.note || ''),
      isActive: !!r.is_active,
      lastGenerated: (r.last_generated as string | null) || null,
      currency: String(r.currency || 'TWD'),
      fxRate: String(r.fx_rate != null ? r.fx_rate : '1'),
      fxFee: Number(r.fx_fee) || 0,
      excludeFromStats,
      includeInStats: !excludeFromStats,
      needsAttention: !!r.needs_attention,
      nextDate,
      updatedAt: r.updated_at,
    };
  });
}
