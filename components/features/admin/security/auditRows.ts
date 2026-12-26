import type { AuditLog } from '../data';
import { API } from '../data';
import { dayStart } from '../clock';

export interface AuditFilter { user: string; group: string; result: string; from: string; to: string }
export const NO_FILTER: AuditFilter = { user: '', group: '', result: '', from: '', to: '' };
export const filterCount = ({ user, group, result, from, to }: AuditFilter) => [user, group, result, from || to].filter(Boolean).length;

/** 常要找的幾類動作。其他動作在「全部動作」裡看得到。 */
export const ACTION_GROUPS: Record<string, readonly string[]> = {
  people: ['admin.user.create', 'admin.user.role_change', 'admin.user.delete', 'account.self_delete', 'recovery_session_start', 'recovery_complete'],
  settings: ['admin.system_settings.update', 'admin.notification_ai.update', 'admin.server_time.update', 'admin.audit.retention_update', 'mega_s4_config_update', 'restic_backup_settings_update'],
  backup: ['download_backup', 'restore_backup', 'restore_failed', 'mega_s4_backup', 'restic_backup_requested', 'export_data_bundle', 'restore_data_bundle'],
  security: ['admin.keyring_rotation.settings_update', 'admin.keyring_rotation.pause', 'admin.keyring_rotation.resume', 'keyring.rotation.completed', 'keyring.rotation.paused', 'admin.cert.deploy', 'admin.cert.delete', 'api_token_create', 'api_token_update', 'api_token_revoke'],
  purge: ['admin.audit.purge', 'admin.login_audit.delete', 'admin.login_audit.batch_delete'],
};
export const RETENTIONS = ['30', '90', '180', '365', 'forever'] as const;
export const PER_PAGE = 50;

const nextDay = (day: string) => { const date = new Date(`${day}T00:00:00Z`); date.setUTCDate(date.getUTCDate() + 1); return date.toISOString().slice(0, 10); };

/** 伺服器比對的是 UTC 的時間文字，日期要先換成帳本時區那一天的開頭與結尾。 */
export function auditParams({ user, group, result, from, to }: AuditFilter, timezone: string): URLSearchParams {
  const params = new URLSearchParams();
  if (user) params.set('user_id', user);
  if (ACTION_GROUPS[group]) params.set('action', ACTION_GROUPS[group].join(','));
  if (result) params.set('result', result);
  if (from) params.set('start', dayStart(timezone, from));
  if (to) params.set('end', new Date(Date.parse(dayStart(timezone, nextDay(to))) - 1).toISOString());
  return params;
}
export function auditUrl(filter: AuditFilter, page: number, timezone: string) {
  const params = auditParams(filter, timezone);
  params.set('page', String(page));
  params.set('pageSize', String(PER_PAGE));
  return `${API.audit}?${params}`;
}

/** 譯文的鍵不能有小數點。細節欄位有 retentionDays 和 retention_days 兩種寫法，當成同一個。 */
export const wordKey = (code: string) => code.replace(/[^a-zA-Z0-9]+/g, '_');
export const metaKey = (name: string) => name.replace(/[A-Z]/g, (letter) => `_${letter.toLowerCase()}`);

/** 細節欄位，順序和伺服器相同。沒有內容的不列。 */
export function auditDetails(log: Pick<AuditLog, 'metadata'>): [string, unknown][] {
  let data = log.metadata;
  if (typeof data === 'string') { try { data = JSON.parse(data || '{}'); } catch { return []; } }
  return data && typeof data === 'object' ? Object.entries(data).filter(([, value]) => value !== undefined && value !== null && value !== '') : [];
}
