import type { ReconciliationCsvProfile } from '@/types/api';

export interface Session {
  id: string; accountId?: string | null; sourceKind: string; sourceFormat: string; filename: string; currency: string;
  periodStart: string; periodEnd: string; statementTotal: number; ledgerTotal: number; matchedCount: number;
  counts: { ledger_only: number; statement_only: number; amount_mismatch: number };
  createdAt: number; skippedTypes?: Record<string, number>;
}
export interface SavedProfile { id: string; name: string; profile: ReconciliationCsvProfile | null; updatedAt: number }
export interface AccountOption { id: string; name: string; currency?: string; category?: string; isActive?: boolean | number }
export interface RowError { line?: number; reason?: string }
export const differences = ({ counts }: Pick<Session, 'counts'>) => Number(counts.ledger_only) + Number(counts.statement_only) + Number(counts.amount_mismatch);
