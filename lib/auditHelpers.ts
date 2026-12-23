// lib/auditHelpers.ts — 操作稽核、CSV 工具
import { getDB, saveDB } from './db';
import { uid } from './userDefaults';
import { getRequestIpFromHeaders, getUserAgentFromHeaders } from './loginHelpers';

const AUDIT_METADATA_ALLOWED_KEYS = new Set([
  'rows', 'imported', 'skipped', 'errors', 'warnings', 'byteSize',
  'dateFrom', 'dateTo', 'failure_stage', 'failure_reason',
  'unknown_columns', 'backup_path', 'before_restore_path',
  'filename', 'filterParams',
  // Excel (.xlsx) 匯出格式（issue #261）：記錄本次匯出為 csv 或 xlsx。
  'format',
  'bucket', 'object_key', 'endpoint', 'region',
  'transaction_id', 'attachment_id', 'storage', 'mime_type',
  'linked_transaction_id',
  'path', 'normalizedPath', 'next', 'reason', 'rawUrl', 'pattern',
  // 敏感操作（管理員權限／設定／稽核維運）詳細記錄用的欄位。
  'target_user_id', 'target_email', 'was_admin', 'is_admin',
  'old_role', 'new_role', 'changed_fields', 'setting', 'cert_type',
  'deleted_count', 'requested_count', 'scope', 'log_id', 'self',
  // 清除逾期稽核紀錄（admin.audit.purge）：記錄保留天數與 cutoff。
  'retention_days', 'cutoff',
  // MCP 查詢稽核（見 data-model.md：稽核紀錄擴充）
  'mcp_credential_id', 'mcp_credential_name',
  // MCP 新增交易稽核（003-mcp-write-no-delete，見 data-model.md：稽核紀錄擴充）
  'transaction_summary',
  // MCP 信用卡還款稽核（007-mcp-credit-card-repayment）：存還款摘要 id，對應
  // credit_card_repayment_summaries.id（見 data-model.md：AUDIT_METADATA_ALLOWED_KEYS 新增 1 個鍵）。
  // 刻意不重用 'transaction_id'——該鍵在既有寫入工具語意為單一交易列 id，重用會讓稽核閱讀者誤判
  // 查詢對象（research.md 第 10 節）。
  'repayment_summary_id',
  // API Token／Webhook 管理稽核（008-api-token-webhook，issue #258）。
  // 只記錄識別碼與名稱，絕不記錄 Token 明文或 Webhook 簽章密鑰。
  'api_token_id', 'api_token_name', 'api_token_scopes',
  'webhook_subscription_id', 'webhook_url', 'webhook_events',
  'webhook_delivery_id', 'webhook_event_type', 'webhook_status',
  // 銀行／券商對帳匯入與差異比對稽核（010-bank-broker-reconciliation，issue #251）。
  // 只記錄來源與差異筆數，不記錄帳號或交易明細（明細已存於 reconciliation_items）。
  'reconciliation_session_id', 'reconciliation_profile_id',
  'source_format', 'source_kind', 'statement_total', 'ledger_total',
  'matched', 'ledger_only', 'statement_only', 'amount_mismatch',
  // Passkey 遺失復原碼稽核（issue #308）。只記錄筆數，絕不記錄復原碼明文或雜湊。
  'recovery_code_count', 'removed_passkey_count', 'revoked_session_count', 'revoked_api_token_count', 'revoked_ai_connection_count',
  'unlinked_google', 'disabled_webhook_count', 'removed_push_subscription_count',
  // Keyring rotation scheduler audit metadata (identifiers and sanitized error codes only).
  'purpose', 'rotation_id', 'error_code',
  // 收據與通知辨識：供應商、狀態、辨識出哪些欄位，不含影像與金額。
  'provider', 'status', 'source', 'fields', 'enabled',
  // 完整備份的設定與執行編號。
  'intervalHours', 'retentionDays', 'minimumSnapshots', 'runId',
]);

/** 稽核要記的人與帳本。在共用帳本 auth.userId 是帳本的資料擁有者，不是真正操作的人。 */
export function auditActor(auth: { actorUserId: string; isSharedLedger?: boolean; ledgerId?: string }) {
  return { userId: auth.actorUserId, ledgerId: auth.isSharedLedger ? auth.ledgerId : undefined };
}

export interface WriteAuditArgs {
  userId?: string;
  /** 共用帳本的編號，會寫進 metadata 的 ledger_id。 */
  ledgerId?: string;
  role?: string;
  action: string;
  ipAddress?: string;
  userAgent?: string;
  result?: string;
  isAdminOperation?: boolean;
  metadata?: Record<string, unknown>;
}

export function writeOperationAudit({ userId, ledgerId, role, action, ipAddress, userAgent, result, isAdminOperation, metadata }: WriteAuditArgs): void {
  try {
    const id = uid();
    const timestamp = new Date().toISOString();
    const safeMetadata: Record<string, unknown> = {};
    if (metadata && typeof metadata === 'object') {
      Object.keys(metadata).forEach(k => {
        if (AUDIT_METADATA_ALLOWED_KEYS.has(k)) safeMetadata[k] = metadata[k];
      });
    }
    if (ledgerId) safeMetadata.ledger_id = ledgerId;
    const ua = (userAgent || '').slice(0, 500);
    getDB().run(
      'INSERT INTO data_operation_audit_log (id, user_id, role, action, ip_address, user_agent, timestamp, result, is_admin_operation, metadata) VALUES (?,?,?,?,?,?,?,?,?,?)',
      [id, userId || '', role || 'user', action, ipAddress || '', ua, timestamp, result || 'success', isAdminOperation ? 1 : 0, JSON.stringify(safeMetadata)]
    );
    saveDB();
  } catch (e) {
    try {
      console.error(JSON.stringify({ event: 'audit_write_failed', userId, action, result, error: String((e as Error)?.message || e) }));
    } catch (_) { /* noop */ }
  }
}

/**
 * 從 request + 認證結果記錄一筆敏感操作稽核，自動帶入 IP、User-Agent 與角色。
 * 用於管理員權限變更、系統設定、稽核維運等敏感操作的「詳細記錄」。
 */
export function auditSensitiveAction(
  request: { headers?: unknown } | null | undefined,
  auth: { userId?: string; actorUserId?: string; isSharedLedger?: boolean; ledgerId?: string; isAdmin?: boolean; isSuperAdmin?: boolean } | null | undefined,
  args: { action: string; result?: string; metadata?: Record<string, unknown> }
): void {
  const headers = (request?.headers || {}) as Parameters<typeof getRequestIpFromHeaders>[0];
  const role = auth?.isSuperAdmin ? 'super_admin' : (auth?.isAdmin ? 'admin' : 'user');
  writeOperationAudit({
    userId: auth?.actorUserId || auth?.userId || '',
    ledgerId: auth?.isSharedLedger ? auth.ledgerId : undefined,
    role,
    action: args.action,
    ipAddress: getRequestIpFromHeaders(headers),
    userAgent: getUserAgentFromHeaders(headers),
    result: args.result || 'success',
    isAdminOperation: !!auth?.isAdmin,
    metadata: args.metadata,
  });
}

// 負數不是公式，加上單引號會讓試算表當成文字，不能加總，也匯不回來。
const PLAIN_NUMBER = /^-?\d+(?:\.\d+)?(?:e[+-]\d+)?$/;

function formulaInjectionEscape(value: string): string {
  if (typeof value !== 'string' || PLAIN_NUMBER.test(value)) return value;
  // 內容本來就是單引號接公式符號時也要加，匯入才分得出哪一個是匯出時加的。
  // 有些試算表會先去掉開頭的 Tab 與換行再判斷，所以也要看它們後面的字。
  if (/^'*[\t\r\n]*[=+\-@]/.test(value)) return "'" + value;
  return value;
}

function csvCell(value: unknown): string {
  const raw = value === null || value === undefined ? '' : String(value);
  const escaped = formulaInjectionEscape(raw);
  if (/[",\n\r]/.test(escaped)) return '"' + escaped.replace(/"/g, '""') + '"';
  return escaped;
}

export function buildCsv(headers: string[], rows: unknown[][]): string {
  const BOM = '﻿';
  const headerLine = headers.map(csvCell).join(',');
  const lines = [headerLine];
  for (const row of rows) {
    lines.push(row.map(csvCell).join(','));
  }
  return BOM + lines.join('\r\n') + '\r\n';
}

const HASH_SEP = '\x01';

export function makeTxHash(
  date: string,
  type: string,
  categoryId: string,
  amount: number | string,
  accountId: string,
  note: string
): string {
  return [date || '', type || '', categoryId || '', String(amount || ''), accountId || '', note || ''].join(HASH_SEP);
}

export function isValidIso8601Date(s: unknown): boolean {
  if (typeof s !== 'string') return false;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const ts = Date.parse(s);
  return !Number.isNaN(ts);
}
