// lib/transactionMutationCore.ts — 單筆交易更新／刪除共用核心。
//
// 站內 /api/transactions/[txId]（Cookie 認證）與公開 /api/v1/transactions/[id]
// （API Token 認證）共用同一套欄位驗證與寫入語意，避免兩邊複製貼上後分歧；
// 差異只在認證、帳本範圍解析與回應包裝，由各 route 負責。
//
// restrictToIncomeExpense（公開 API 用）：只允許一般收支交易（不含轉帳腳與
// 自動產生的手續費副交易，與 v1 清單／新增的對外語意一致），且分類類型
// 必須與交易類型相同；不符合的既有交易一律回 404，不揭露其存在。
import { getDB, queryOne, saveDB } from './db';
import { convertToTwd, normalizeDate, resolveOverseasFee } from './accountHelpers';
import { ownsResource, assertOptimisticLock, lockErrorBody } from './resourceHelpers';
import { computeTwdAmount } from './moneyDecimal';
import { insertFeeTransaction } from './overseasFee';
import { findTransactionEditBlock } from './transactionEditRules';
import { deleteTransactionCascade, isDisabledCreditCard } from './transactionWriteCore';
import { emitTransactionEvent } from './transactionWebhooks';
import {
  assertTagsUsable,
  deleteLinksForTransactions,
  getTagIdsForTransaction,
  setTransactionTags,
  TagError,
} from './transactionTags';
import { dedupeIds, TAGGABLE_TYPES, TAG_MAX_PER_TRANSACTION } from './transactionTagRules';

export interface TransactionRow {
  id: string;
  user_id: string;
  type: string;
  amount: number;
  currency: string | null;
  original_amount: number | null;
  fx_rate: string | number | null;
  fx_fee: number | null;
  twd_amount: number | null;
  date: string;
  category_id: string | null;
  account_id: string | null;
  transfer_to_account_id: string | null;
  note: string | null;
  exclude_from_stats: number | null;
  is_fx_fee: number | null;
  linked_id: string | null;
  source_recurring_id: string | null;
  scheduled_date: string | null;
  ai_created: number | null;
  note_ai_modified: number | null;
  pre_ai_note: string | null;
  created_at: string | number | null;
  updated_at: string | number | null;
}

export interface UpdateTransactionRequest {
  expectedUpdatedAt?: number | string | null;
  expected_updated_at?: number | string | null;
  type?: string;
  amount?: number | string;
  originalAmount?: number | string;
  currency?: string;
  fxRate?: number | string | null;
  fxFee?: number | string | null;
  date?: string | null;
  categoryId?: string | null;
  accountId?: string | null;
  note?: string | null;
  excludeFromStats?: boolean;
  tagIds?: string[];
}

export interface TransactionMutationResult {
  status: number;
  body: Record<string, unknown>;
  /** 更新成功時的新交易摘要（公開 API 回應包裝用；站內回應維持原形狀）。 */
  transaction?: {
    id: string;
    type: string;
    amount: number;
    originalAmount: number;
    currency: string;
    date: string;
    categoryId: string | null;
    accountId: string | null;
    note: string;
    excludeFromStats: boolean;
    updatedAt: number;
  };
}

const TRANSACTION_TYPES = new Set(['income', 'expense', 'transfer_in', 'transfer_out']);
const INCOME_EXPENSE_TYPES = new Set(['income', 'expense']);

function asRow<T>(row: Record<string, string | number | null> | null): T | null {
  return row as unknown as T | null;
}

export function getOwnedTransaction(txId: string, userId: string): TransactionRow | null {
  return ownsResource('transactions', 'id', txId, userId) as TransactionRow | null;
}

function validationError(error: string, field?: string): TransactionMutationResult {
  return { status: 400, body: { error, code: 'ValidationError', ...(field ? { field } : {}) } };
}

function isPubliclyVisible(row: TransactionRow): boolean {
  return INCOME_EXPENSE_TYPES.has(row.type) && Number(row.is_fx_fee) !== 1;
}

/**
 * 整份表單覆寫更新（與站內 PATCH/PUT 相同語意：type／date／amount 必填，
 * categoryId／accountId 省略或 null 代表清除，tagIds 省略代表不變更標籤）。
 */
export function updateTransactionCore(input: {
  userId: string;
  txId: string;
  body: UpdateTransactionRequest;
  restrictToIncomeExpense?: boolean;
}): TransactionMutationResult {
  const { userId, txId, body } = input;
  const restrict = input.restrictToIncomeExpense === true;
  const existing = getOwnedTransaction(txId, userId);
  if (!existing || (restrict && !isPubliclyVisible(existing))) {
    return {
      status: 404,
      body: restrict
        ? { error: '找不到交易', code: 'NotFound' }
        : { error: '資源不存在或無權限', code: 'NotFound' },
    };
  }

  const editBlock = findTransactionEditBlock(existing);
  if (editBlock) {
    return { status: editBlock.status, body: { error: editBlock.message, code: editBlock.code } };
  }

  if (body.expectedUpdatedAt != null || body.expected_updated_at != null) {
    try {
      const expected = body.expectedUpdatedAt ?? body.expected_updated_at;
      assertOptimisticLock('transactions', 'id', txId, expected);
    } catch (e) {
      const lock = lockErrorBody(e);
      return { status: lock.status, body: lock.body };
    }
  }

  if ((existing.type === 'transfer_in' || existing.type === 'transfer_out') &&
      (body.type != null && body.type !== existing.type)) {
    return {
      status: 422,
      body: {
        error: '轉帳交易僅能整對刪除，無法逐筆變更類型（請改用刪除後重建）',
        code: 'TransferImmutable',
      },
    };
  }

  const { type, amount, categoryId, accountId, note, excludeFromStats } = body;
  if (categoryId != null && typeof categoryId !== 'string') {
    return validationError('categoryId 格式無效', 'categoryId');
  }
  if (accountId != null && typeof accountId !== 'string') {
    return validationError('accountId 格式無效', 'accountId');
  }
  if (note != null && typeof note !== 'string') {
    return validationError('note 格式無效', 'note');
  }
  const date = normalizeDate(body.date);
  if (!date) return validationError('日期格式無效', 'date');
  if (!type || !TRANSACTION_TYPES.has(type) || (restrict && !INCOME_EXPENSE_TYPES.has(type))) {
    return validationError(
      restrict ? 'type 必須為 income 或 expense' : '交易類型無效',
      'type',
    );
  }

  if (categoryId) {
    const catRow = asRow<{ parent_id: string | null; type: string | null }>(queryOne(
      'SELECT parent_id, type FROM categories WHERE id = ? AND user_id = ?',
      [categoryId, userId],
    ));
    if (!catRow) return validationError('分類不存在或無權限', 'categoryId');
    if (!catRow.parent_id) {
      return validationError('交易必須指派至子分類，不能直接掛在父分類底下', 'categoryId');
    }
    if (restrict && catRow.type !== type) {
      return validationError('分類類型必須與交易類型相同', 'categoryId');
    }
  }
  if (accountId) {
    const accOwned = queryOne('SELECT id FROM accounts WHERE id = ? AND user_id = ?', [accountId, userId]);
    if (!accOwned) return validationError('帳戶不存在或無權限', 'accountId');
  }
  if (type === 'expense' && isDisabledCreditCard(userId, accountId || null)) {
    return { status: 409, body: { error: '此信用卡已停用，無法新增刷卡消費', code: 'CreditCardDisabled' } };
  }

  const numAmt = Number(body.originalAmount ?? amount);
  if (!Number.isFinite(numAmt) || numAmt <= 0) {
    return validationError('金額必須大於 0', 'amount');
  }

  let converted;
  try {
    converted = convertToTwd(Number(body.originalAmount ?? amount), body.currency || 'TWD', body.fxRate, userId);
  } catch (e) {
    return validationError(e instanceof Error ? e.message : '金額格式錯誤');
  }

  // 手續費另存為獨立交易，故原交易 twd_amount 不含手續費（fx_fee=0）。
  const fxFee = resolveOverseasFee({
    userId,
    accountId: accountId || null,
    currency: converted.currency,
    twdBase: converted.twdAmount,
    clientFxFee: body.fxFee,
  });
  const twdAmountInt = computeTwdAmount(
    Math.round(converted.originalAmount * 100) / 100,
    converted.fxRate,
    0,
  );

  // tagIds 未提供＝不變更標籤；提供陣列＝完整取代（空陣列＝清空）。標籤變更不影響金額與分類。
  const tagIdsInput = Array.isArray(body.tagIds) ? dedupeIds(body.tagIds) : null;
  if (tagIdsInput) {
    if (tagIdsInput.length > TAG_MAX_PER_TRANSACTION) {
      return {
        status: 400,
        body: { error: `每筆交易最多 ${TAG_MAX_PER_TRANSACTION} 個標籤`, code: 'TagLimitExceeded' },
      };
    }
    if (tagIdsInput.length > 0 && !TAGGABLE_TYPES.has(type)) {
      return { status: 422, body: { error: '標籤僅支援收入與支出交易', code: 'TagUnsupportedType' } };
    }
    try {
      // 寫入前完整驗證，避免 UPDATE 已套用後才因標籤錯誤回傳失敗
      if (tagIdsInput.length > 0 && Number(existing.is_fx_fee) === 1) {
        return { status: 422, body: { error: '標籤僅支援收入與支出交易', code: 'TagUnsupportedType' } };
      }
      const currentTagIds = new Set(getTagIdsForTransaction(userId, txId));
      assertTagsUsable(userId, tagIdsInput.filter((i) => !currentTagIds.has(i)), true);
      assertTagsUsable(userId, tagIdsInput.filter((i) => currentTagIds.has(i)), false);
    } catch (e) {
      if (e instanceof TagError) return { status: e.status, body: { error: e.message, code: e.code } };
      throw e;
    }
  }

  // updated_at 單調遞增，避免同一毫秒內連續更新讓樂觀鎖失效。
  const nowMs = Math.max(Date.now(), (Number(existing.updated_at) || 0) + 1);
  // 005 FR-003／Edge Cases：整份表單覆寫協定恆送出 note，故以「新舊 note 值是否真的不同」判斷
  // 是否清除「備註經 AI 修改」標記與快照；相同（表單重送同值）則原樣保留。純記憶體字串比對，
  // 不新增資料庫往返（existing 已由 getOwnedTransaction() 完整 SELECT *）。
  const nextNote = note || '';
  const noteChanged = nextNote !== (existing.note || '');
  const nextNoteAiModified = noteChanged ? 0 : (existing.note_ai_modified || 0);
  const nextPreAiNote = noteChanged ? '' : (existing.pre_ai_note || '');
  const db = getDB();
  db.run(
    'UPDATE transactions SET type=?, amount=?, currency=?, original_amount=?, fx_rate=?, fx_fee=?, twd_amount=?, date=?, category_id=?, account_id=?, note=?, exclude_from_stats=?, note_ai_modified=?, pre_ai_note=?, updated_at=? WHERE id=? AND user_id=?',
    [type, twdAmountInt, converted.currency, converted.originalAmount, converted.fxRate, 0, twdAmountInt, date, categoryId || null, accountId || null, note || '', excludeFromStats ? 1 : 0, nextNoteAiModified, nextPreAiNote, nowMs, txId, userId],
  );

  // 同步配對的手續費獨立交易：依新狀態建立／更新／刪除（自動同步重算）。
  const existingFeeId = existing.linked_id || '';
  if (type === 'expense' && fxFee > 0) {
    if (existingFeeId) {
      db.run(
        'UPDATE transactions SET amount=?, original_amount=?, twd_amount=?, date=?, category_id=?, account_id=?, exclude_from_stats=?, updated_at=? WHERE id=? AND user_id=? AND is_fx_fee=1',
        [fxFee, fxFee, fxFee, date, categoryId || null, accountId || null, excludeFromStats ? 1 : 0, nowMs, existingFeeId, userId],
      );
    } else {
      const feeId = insertFeeTransaction(db, {
        userId, mainId: txId, feeAmount: fxFee, date,
        categoryId, accountId, excludeFromStats,
      });
      db.run('UPDATE transactions SET linked_id = ? WHERE id = ? AND user_id = ?', [feeId, txId, userId]);
    }
  } else if (existingFeeId) {
    db.run('DELETE FROM transactions WHERE id = ? AND user_id = ? AND is_fx_fee = 1', [existingFeeId, userId]);
    db.run("UPDATE transactions SET linked_id = '' WHERE id = ? AND user_id = ?", [txId, userId]);
  }

  if (!TAGGABLE_TYPES.has(type)) {
    deleteLinksForTransactions(userId, [txId]);
  } else if (tagIdsInput) {
    try {
      setTransactionTags(userId, txId, tagIdsInput);
    } catch (e) {
      if (!(e instanceof TagError)) throw e;
      return { status: e.status, body: { error: e.message, code: e.code } };
    }
  }

  saveDB();
  emitTransactionEvent(userId, 'transaction.updated', {
    id: txId,
    type,
    amount: twdAmountInt,
    currency: converted.currency,
    date,
    account_id: accountId || null,
    category_id: categoryId || null,
    note: nextNote,
  });
  return {
    status: 200,
    body: { ok: true, fxFee, updatedAt: nowMs },
    transaction: {
      id: txId,
      type,
      amount: twdAmountInt,
      originalAmount: converted.originalAmount,
      currency: converted.currency,
      date,
      categoryId: categoryId || null,
      accountId: accountId || null,
      note: nextNote,
      excludeFromStats: !!excludeFromStats,
      updatedAt: nowMs,
    },
  };
}

/**
 * 硬刪除（與站內 DELETE 相同語意）：連同連動的手續費副交易、附件與標籤連結
 * 一併刪除，並觸發 transaction.deleted Webhook。無軟刪除／回收站。
 */
export async function deleteTransactionCore(input: {
  userId: string;
  txId: string;
  expectedUpdatedAt?: number | string | null;
  restrictToIncomeExpense?: boolean;
}): Promise<TransactionMutationResult> {
  const { userId, txId } = input;
  const restrict = input.restrictToIncomeExpense === true;
  const tx = getOwnedTransaction(txId, userId);
  if (!tx || (restrict && !isPubliclyVisible(tx))) {
    return {
      status: 404,
      body: restrict ? { error: '找不到交易', code: 'NotFound' } : { error: 'NotFound' },
    };
  }

  if (input.expectedUpdatedAt != null) {
    try {
      assertOptimisticLock('transactions', 'id', txId, input.expectedUpdatedAt);
    } catch (e) {
      const lock = lockErrorBody(e);
      return { status: lock.status, body: lock.body };
    }
  }

  await deleteTransactionCascade(userId, txId, tx.linked_id || '');
  emitTransactionEvent(userId, 'transaction.deleted', {
    id: txId,
    type: tx.type,
    amount: Number(tx.amount) || 0,
    currency: tx.currency || 'TWD',
    date: tx.date || '',
    account_id: tx.account_id || null,
    category_id: tx.category_id || null,
    note: tx.note || '',
  });
  return { status: 200, body: { ok: true } };
}
