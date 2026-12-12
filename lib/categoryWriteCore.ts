// lib/categoryWriteCore.ts — 分類建立／更新／刪除的共用寫入核心。
// 從 app/api/categories（站內）抽出，供站內 Route Handler 與公開 API
// app/api/v1/categories 共用，確保父子層級、類型、重複名稱與刪除保護
// 語意完全一致（比照 lib/accountWriteCore.ts 的共用核心模式）。
// 呼叫端須先完成認證與帳本授權（傳入 dataOwnerId），本模組只做輸入驗證與
// 寫入，不重新驗證身份；驗證失敗以既有錯誤形狀回傳，由呼叫端映射回應。
import { getDB, queryAll, queryOne, saveDB } from './db';
import { writeInvoices } from './invoiceStore';
import { uid } from './userDefaults';

export type CategoryType = 'income' | 'expense';

export interface CategoryRecord {
  id: string;
  name: string;
  type: string;
  color: string;
  isDefault: boolean;
  sortOrder: number;
  parentId: string | null;
}

export interface CategoryWriteRequest {
  name?: unknown;
  type?: unknown;
  color?: unknown;
  parentId?: unknown;
}

export interface CategoryWriteFailure {
  ok: false;
  status: number;
  body: { error: string; code?: string; field?: string };
}

export type CategoryWriteResult =
  | { ok: true; category: CategoryRecord }
  | CategoryWriteFailure;

export type CategoryDeleteResult =
  | { ok: true; deletedIds: string[] }
  | CategoryWriteFailure;

interface CategoryRow {
  id: string;
  user_id: string;
  name: string;
  type: string;
  color: string;
  is_default: number | null;
  sort_order: number;
  parent_id: string | null;
}

function failure(
  status: number,
  body: { error: string; code?: string; field?: string },
): CategoryWriteFailure {
  return { ok: false, status, body };
}

function isValidColor(c: unknown): c is string {
  return typeof c === 'string' && /^#[0-9A-Fa-f]{6}$/.test(c);
}

function toRecord(row: CategoryRow): CategoryRecord {
  return {
    id: String(row.id),
    name: String(row.name),
    type: String(row.type),
    color: String(row.color),
    isDefault: Number(row.is_default) === 1,
    sortOrder: Number(row.sort_order) || 0,
    parentId: row.parent_id || null,
  };
}

export function getCategory(userId: string, id: string): CategoryRecord | null {
  const row = queryOne(
    'SELECT id, user_id, name, type, color, is_default, sort_order, parent_id FROM categories WHERE id = ? AND user_id = ?',
    [id, userId],
  ) as CategoryRow | null;
  return row ? toRecord(row) : null;
}

interface ResolvedCategoryFields {
  name: string;
  type: CategoryType;
  color: string;
  parentId: string;
}

/**
 * 驗證分類欄位與父子關係（站內既有規則）：
 * 名稱不可為空、type 僅 income/expense、顏色 #RRGGBB、父分類須存在且為
 * 頂層且類型相同、同層名稱不可重複、不可設自己為父分類。
 * 額外守護（不改變合法操作語意）：已有子分類者不可再掛到父分類下
 * （否則形成三層）、變更 type 時子分類類型必須仍一致。
 */
function validateCategoryFields(
  userId: string,
  fields: ResolvedCategoryFields,
  selfId: string | null,
): CategoryWriteFailure | null {
  const { name, type, color, parentId } = fields;
  if (!name) return failure(400, { error: '分類名稱不可為空', code: 'ValidationError', field: 'name' });
  if (type !== 'income' && type !== 'expense') {
    return failure(400, { error: '分類類型不正確', code: 'ValidationError', field: 'type' });
  }
  if (!isValidColor(color)) {
    return failure(400, { error: '顏色格式不正確', code: 'ValidationError', field: 'color' });
  }
  if (selfId && selfId === parentId) {
    return failure(400, { error: '分類不可設為自己的父分類', code: 'ValidationError', field: 'parentId' });
  }

  if (selfId) {
    const children = queryAll(
      'SELECT id, type FROM categories WHERE user_id = ? AND parent_id = ?',
      [userId, selfId],
    ) as unknown as Array<{ id: string; type: string }>;
    if (children.length > 0) {
      if (parentId) {
        return failure(400, { error: '已有子分類的分類不可再設為子分類', code: 'ValidationError', field: 'parentId' });
      }
      if (children.some((child) => child.type !== type)) {
        return failure(400, { error: '子分類類型必須與父分類相同', code: 'ValidationError', field: 'type' });
      }
    }
  }

  if (parentId) {
    const parent = queryOne(
      'SELECT id, type, parent_id FROM categories WHERE id = ? AND user_id = ?',
      [parentId, userId],
    ) as CategoryRow | null;
    if (!parent) return failure(400, { error: '父分類不存在', code: 'ValidationError', field: 'parentId' });
    if (parent.parent_id !== '' && parent.parent_id !== null) {
      return failure(400, { error: '不可在子分類底下再新增子分類', code: 'ValidationError', field: 'parentId' });
    }
    if (parent.type !== type) {
      return failure(400, { error: '子分類類型必須與父分類相同', code: 'ValidationError', field: 'type' });
    }
    const dup = selfId
      ? queryOne(
          'SELECT id FROM categories WHERE user_id = ? AND parent_id = ? AND name = ? AND id != ?',
          [userId, parentId, name, selfId],
        )
      : queryOne(
          'SELECT id FROM categories WHERE user_id = ? AND parent_id = ? AND name = ?',
          [userId, parentId, name],
        );
    if (dup) return failure(400, { error: '同父分類下名稱不可重複', code: 'ValidationError', field: 'name' });
  } else {
    const dup = selfId
      ? queryOne(
          "SELECT id FROM categories WHERE user_id = ? AND type = ? AND name = ? AND (parent_id = '' OR parent_id IS NULL) AND id != ?",
          [userId, type, name, selfId],
        )
      : queryOne(
          "SELECT id FROM categories WHERE user_id = ? AND type = ? AND name = ? AND (parent_id = '' OR parent_id IS NULL)",
          [userId, type, name],
        );
    if (dup) return failure(400, { error: '同類型下父分類名稱不可重複', code: 'ValidationError', field: 'name' });
  }
  return null;
}

export function createCategory(
  userId: string,
  body: CategoryWriteRequest,
): CategoryWriteResult {
  const fields: ResolvedCategoryFields = {
    name: typeof body.name === 'string' ? body.name.trim() : '',
    type: body.type as CategoryType,
    color: body.color as string,
    parentId: body.parentId == null ? '' : String(body.parentId),
  };
  const invalid = validateCategoryFields(userId, fields, null);
  if (invalid) return invalid;

  const id = uid();
  const maxOrder =
    Number(
      (queryOne('SELECT COALESCE(MAX(sort_order),0) as m FROM categories WHERE user_id = ?', [
        userId,
      ]) as { m: number } | null)?.m,
    ) || 0;
  getDB().run(
    'INSERT INTO categories (id, user_id, name, type, color, is_default, sort_order, parent_id) VALUES (?,?,?,?,?,0,?,?)',
    [id, userId, fields.name, fields.type, fields.color, maxOrder + 1, fields.parentId],
  );
  saveDB();
  const created = getCategory(userId, id);
  if (!created) return failure(500, { error: '建立分類失敗', code: 'ServerError' });
  return { ok: true, category: created };
}

/**
 * 更新分類。partial=true（公開 API PATCH）時未提供的欄位沿用現值；
 * partial=false（站內 PUT）維持既有全欄位必填語意（parentId 省略視為頂層）。
 */
export function updateCategory(
  userId: string,
  id: string,
  body: CategoryWriteRequest,
  options: { partial?: boolean } = {},
): CategoryWriteResult {
  return writeInvoices(userId, () => {
    const existing = getCategory(userId, id);
    if (!existing) return failure(404, { error: '分類不存在或無權限', code: 'NotFound' });

    const partial = options.partial === true;
    const fields: ResolvedCategoryFields = {
      name:
        partial && body.name === undefined
          ? existing.name
          : typeof body.name === 'string'
            ? body.name.trim()
            : '',
      type: (partial && body.type === undefined ? existing.type : body.type) as CategoryType,
      color: (partial && body.color === undefined ? existing.color : body.color) as string,
      parentId:
        partial && body.parentId === undefined
          ? existing.parentId || ''
          : body.parentId == null
            ? ''
            : String(body.parentId),
    };
    const invalid = validateCategoryFields(userId, fields, id);
    if (invalid) return invalid;

    const db = getDB();
    db.run(
      'UPDATE categories SET name = ?, type = ?, color = ?, parent_id = ? WHERE id = ? AND user_id = ?',
      [fields.name, fields.type, fields.color, fields.parentId, id, userId],
    );
    if (existing.type === 'expense' && fields.type === 'income') {
      db.run('UPDATE expense_invoice_items SET category_id = NULL WHERE user_id = ? AND category_id = ?', [userId, id]);
    }
    const updated = getCategory(userId, id);
    if (!updated) return failure(404, { error: '分類不存在或無權限', code: 'NotFound' });
    return { ok: true, category: updated };
  });
}

/**
 * 刪除分類（站內既有語意）：自身或子分類已有交易紀錄時拒絕（400）；
 * 無交易時連同子分類一併刪除。預設分類無額外保護（與站內一致，
 * 可由 restore-defaults 還原）。
 */
export function deleteCategory(userId: string, id: string): CategoryDeleteResult {
  try {
    return writeInvoices(userId, () => {
      const existing = getCategory(userId, id);
      if (!existing) return failure(404, { error: '分類不存在或無權限', code: 'NotFound' });

      const ownTx = queryOne(
        'SELECT id FROM transactions WHERE user_id = ? AND category_id = ? LIMIT 1',
        [userId, id],
      );
      if (ownTx) return failure(400, { error: '此子分類已有交易紀錄，不可刪除' });

      const childRows = queryAll(
        'SELECT id FROM categories WHERE user_id = ? AND parent_id = ?',
        [userId, id],
      ) as unknown as Array<{ id: string }>;
      const childIds = childRows.map((row) => String(row.id));

      if (childIds.length > 0) {
        const placeholders = childIds.map(() => '?').join(', ');
        const childTx = queryOne(
          `SELECT category_id FROM transactions WHERE user_id = ? AND category_id IN (${placeholders}) LIMIT 1`,
          [userId, ...childIds],
        );
        if (childTx) return failure(400, { error: '子分類已有交易紀錄，父分類不可刪除' });
      }

      const deletedIds = [id, ...childIds];
      const db = getDB();
      for (const categoryId of deletedIds) {
        db.run('DELETE FROM categories WHERE id = ? AND user_id = ?', [categoryId, userId]);
      }
      return { ok: true, deletedIds };
    });
  } catch {
    return failure(500, { error: '刪除分類失敗', code: 'ServerError' });
  }
}
