// lib/v1Transactions.ts — 公開 API（/api/v1）交易的對外形狀與列表游標。
//
// 清單與單筆查詢共用同一序列化，避免欄位漂移；游標為不透明字串
// （base64url JSON），內含排序鍵 (date, created_at, id)，與清單的
// ORDER BY date DESC, created_at DESC, id DESC 對應，保證分頁不重不漏。
import { isValidIsoDate } from './userTime';

export interface V1TransactionRow {
  id: string;
  type: string;
  amount: number | string | null;
  currency: string | null;
  original_amount: number | string | null;
  twd_amount: number | string | null;
  date: string | null;
  category_id: string | null;
  account_id: string | null;
  note: string | null;
  exclude_from_stats: number | null;
  created_at?: number | string | null;
  updated_at?: number | string | null;
}

/** 對外只暴露整合方需要且穩定的欄位（不含 AI 標記、手續費連結等內部欄位）。 */
export function serializeV1Transaction(row: V1TransactionRow) {
  return {
    id: String(row.id),
    type: String(row.type),
    amount: Number(row.twd_amount) || Number(row.amount) || 0, // 舊版匯入的 twd_amount 可能是 0
    originalAmount: row.original_amount == null ? null : Number(row.original_amount),
    currency: String(row.currency || 'TWD'),
    date: String(row.date || ''),
    categoryId: row.category_id || null,
    accountId: row.account_id || null,
    note: String(row.note || ''),
    excludeFromStats: Number(row.exclude_from_stats) === 1,
    updatedAt: Number(row.updated_at) || 0,
  };
}

export interface V1TransactionCursor {
  date: string;
  createdAt: number;
  id: string;
}

const CURSOR_MAX_LENGTH = 512;

export function encodeV1TransactionCursor(row: V1TransactionRow): string {
  const payload: V1TransactionCursor = {
    date: String(row.date || ''),
    createdAt: Number(row.created_at) || 0,
    id: String(row.id),
  };
  return Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
}

/** 嚴格解析游標；任何格式不符回 null（呼叫端回 400）。 */
export function decodeV1TransactionCursor(raw: string): V1TransactionCursor | null {
  if (!raw || raw.length > CURSOR_MAX_LENGTH || !/^[A-Za-z0-9_-]+$/.test(raw)) return null;
  let parsed: unknown;
  try {
    parsed = JSON.parse(Buffer.from(raw, 'base64url').toString('utf8'));
  } catch {
    return null;
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null;
  const keys = Object.keys(parsed).sort();
  if (keys.length !== 3 || keys[0] !== 'createdAt' || keys[1] !== 'date' || keys[2] !== 'id') return null;
  const { date, createdAt, id } = parsed as Record<string, unknown>;
  if (typeof date !== 'string' || !isValidIsoDate(date)) return null;
  if (typeof createdAt !== 'number' || !Number.isSafeInteger(createdAt) || createdAt < 0) return null;
  if (typeof id !== 'string' || !id || id.length > 128) return null;
  return { date, createdAt, id };
}
