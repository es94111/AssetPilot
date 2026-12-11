// lib/auditRetention.ts — 資料稽核紀錄保留政策（單一事實來源）
//
// system_settings.audit_log_retention_days 的合法值為 30 / 90 / 180 / 365 / forever，
// 未設定（null / 空字串）時預設 90 天。任何刪除 data_operation_audit_log 的路徑
// （手動 purge、請求觸發的自動 prune）都必須經此模組計算 cutoff，
// 只刪除 timestamp < cutoff 的逾期紀錄，永遠不刪保留期內的紀錄。
// 設定值無效時一律不刪（保守），避免誤刪稽核軌跡。

export const AUDIT_RETENTION_VALUES = ['30', '90', '180', '365', 'forever'] as const;
export const AUDIT_RETENTION_DEFAULT = '90';
export const AUDIT_PURGE_CONFIRM = 'PURGE_EXPIRED_AUDIT_LOGS';

export type AuditRetention =
  | { ok: true; value: string; retentionDays: number | null } // retentionDays null = forever
  | { ok: false; value: string };

/** 解析保留設定。null/undefined/空字串視為未設定，採預設 90 天；其他無效值回 ok:false。 */
export function parseAuditRetention(raw: unknown): AuditRetention {
  if (raw === null || raw === undefined || raw === '') {
    return { ok: true, value: AUDIT_RETENTION_DEFAULT, retentionDays: 90 };
  }
  const value = String(raw).trim();
  if (value === 'forever') return { ok: true, value, retentionDays: null };
  if (['30', '90', '180', '365'].includes(value)) {
    return { ok: true, value, retentionDays: Number(value) };
  }
  return { ok: false, value };
}

/**
 * 計算逾期 cutoff（ISO 字串，毫秒精確）：timestamp < cutoff 者為逾期。
 * forever 回 null（不刪任何紀錄）；無效設定回 undefined（呼叫端必須不刪並回錯誤）。
 */
export function auditRetentionCutoff(raw: unknown, nowMs: number = Date.now()): string | null | undefined {
  const parsed = parseAuditRetention(raw);
  if (!parsed.ok) return undefined;
  if (parsed.retentionDays === null) return null;
  return new Date(nowMs - parsed.retentionDays * 86400 * 1000).toISOString();
}

export interface PurgeExpiredResult {
  deleted: number;
  retentionDays: string;
  cutoff: string | null;
}

interface PurgeDb {
  run(sql: string, params?: Array<string | number | null>): void;
  getRowsModified(): number;
}

/**
 * 只刪除超過保留天數的 data_operation_audit_log 紀錄。
 * forever 時不執行刪除、deleted=0；設定無效時拋錯且不刪任何紀錄。
 */
export function purgeExpiredAuditLogs(
  db: PurgeDb,
  rawRetention: unknown,
  nowMs: number = Date.now(),
): PurgeExpiredResult {
  const parsed = parseAuditRetention(rawRetention);
  if (!parsed.ok) {
    throw new Error(`audit_log_retention_days 設定值無效：${parsed.value}`);
  }
  if (parsed.retentionDays === null) {
    return { deleted: 0, retentionDays: 'forever', cutoff: null };
  }
  const cutoff = new Date(nowMs - parsed.retentionDays * 86400 * 1000).toISOString();
  db.run('DELETE FROM data_operation_audit_log WHERE timestamp < ?', [cutoff]);
  return { deleted: db.getRowsModified(), retentionDays: parsed.value, cutoff };
}
