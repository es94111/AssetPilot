// lib/accountWriteCore.ts — 帳戶建立的共用寫入核心。
// 從 app/api/accounts/route.ts（站內）抽出，供站內 Route Handler 與公開 API
// app/api/v1/accounts/route.ts 共用，確保兩者的輸入驗證、正規化與 INSERT 邏輯
// 完全一致（比照 lib/transactionWriteCore.ts 的共用核心模式）。
// 呼叫端須先完成認證與帳本授權（傳入 dataOwnerId），本模組只做輸入驗證與
// 寫入，不重新驗證身份；驗證失敗一律以既有錯誤形狀回傳，由呼叫端映射為
// 各自的 JSON 回應（站內 NextResponse.json／公開 API jsonNoStore）。
import { getDB, queryOne, saveDB } from './db';
import { assertOptimisticLock, lockErrorBody } from './resourceHelpers';
import {
  normalizeCurrency,
  normalizeAccountIcon,
  categoryFromAccountType,
  accountTypeFromCategory,
  normalizeStatementClosingDay,
} from './accountHelpers';
import { uid, todayStr } from './userDefaults';

export type AccountCategory = 'bank' | 'credit_card' | 'cash' | 'virtual_wallet' | 'securities';

export interface CreateAccountRequest {
  name?: string;
  initialBalance?: number | string;
  currency?: string;
  icon?: string;
  category?: string;
  accountType?: string;
  excludeFromTotal?: boolean;
  linkedBankId?: string | null;
  overseasFeeRate?: number | string | null;
  statementClosingDay?: number | string | null;
  isActive?: boolean;
}

export interface CreatedAccount {
  id: string;
  name: string;
  category: AccountCategory;
  accountType: string;
  initialBalance: number;
  currency: string;
  icon: string;
  excludeFromTotal: boolean;
  linkedBankId: string | null;
  overseasFeeRate: number | null;
  statementClosingDay: number | null;
  isActive: boolean;
  updatedAt: number;
}

export interface CreateAccountFailure {
  ok: false;
  status: number;
  body: { error: string; code?: string; field?: string };
}

export type CreateAccountResult =
  | { ok: true; account: CreatedAccount }
  | CreateAccountFailure;

const VALID_CATEGORIES: AccountCategory[] = [
  'bank',
  'credit_card',
  'cash',
  'virtual_wallet',
  'securities',
];

function failure(
  status: number,
  body: { error: string; code?: string; field?: string },
): CreateAccountFailure {
  return { ok: false, status, body };
}

export function toAccountCategory(
  value: unknown,
  accountType?: string,
): AccountCategory {
  return VALID_CATEGORIES.includes(value as AccountCategory)
    ? (value as AccountCategory)
    : (categoryFromAccountType(accountType || '') as AccountCategory);
}

/**
 * 建立帳戶（支付帳戶／信用卡／證券戶等全部帳戶類型）。
 * 驗證規則與站內 POST /api/accounts 完全一致：
 * 名稱 1~64 字元、海外手續費率 0~100、結帳日 1~31、
 * linkedBankId 必須為同一資料擁有者的銀行帳戶、初始餘額為有限數值。
 */
export function createAccount(
  userId: string,
  body: CreateAccountRequest,
): CreateAccountResult {
  const category = toAccountCategory(body.category, body.accountType);
  const safeName = String(body.name || '').trim();
  if (safeName.length < 1 || safeName.length > 64) {
    return failure(400, {
      error: '名稱必須為 1~64 字元',
      code: 'ValidationError',
      field: 'name',
    });
  }
  const currency = normalizeCurrency(body.currency);
  const safeIcon = normalizeAccountIcon(body.icon);
  const safeAccountType = accountTypeFromCategory(category);
  const safeExclude = body.excludeFromTotal ? 1 : 0;
  const safeActive = category === 'credit_card' && body.isActive === false ? 0 : 1;

  let safeOverseasFeeRate: number | null = null;
  if (category === 'credit_card' && body.overseasFeeRate != null) {
    const v = Number(body.overseasFeeRate);
    if (!Number.isFinite(v) || v < 0 || v > 100) {
      return failure(400, {
        error: '海外手續費率須為 0~100（百分比）',
        code: 'ValidationError',
        field: 'overseasFeeRate',
      });
    }
    safeOverseasFeeRate = Math.round(v * 100) / 100;
  }

  let safeClosingDay: number | null = null;
  if (
    category === 'credit_card' &&
    body.statementClosingDay != null &&
    body.statementClosingDay !== ''
  ) {
    safeClosingDay = normalizeStatementClosingDay(body.statementClosingDay);
    if (safeClosingDay == null) {
      return failure(400, {
        error: '結帳日須為 1~31',
        code: 'ValidationError',
        field: 'statementClosingDay',
      });
    }
  }

  let safeLinkedBankId: string | null = null;
  if (category === 'credit_card' && body.linkedBankId) {
    const bankRow = queryOne(
      "SELECT id FROM accounts WHERE id = ? AND user_id = ? AND (category = 'bank' OR account_type = '銀行')",
      [String(body.linkedBankId), userId],
    ) as { id: string } | null;
    if (!bankRow) {
      return failure(400, { error: '指定的銀行帳戶不存在' });
    }
    safeLinkedBankId = String(body.linkedBankId);
  }

  const parsedInitialBalance =
    body.initialBalance == null || body.initialBalance === ''
      ? 0
      : Number(body.initialBalance);
  if (!Number.isFinite(parsedInitialBalance)) {
    return failure(400, {
      error: '初始餘額必須為有限數值',
      code: 'ValidationError',
      field: 'initialBalance',
    });
  }

  const id = uid();
  const nowMs = Date.now();
  const safeInitialBalance = Math.round(parsedInitialBalance);
  getDB().run(
    'INSERT INTO accounts (id, user_id, name, category, initial_balance, currency, icon, exclude_from_total, linked_bank_id, overseas_fee_rate, statement_closing_day, account_type, is_active, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
    [
      id,
      userId,
      safeName,
      category,
      safeInitialBalance,
      currency,
      safeIcon,
      safeExclude,
      safeLinkedBankId,
      safeOverseasFeeRate,
      safeClosingDay,
      safeAccountType,
      safeActive,
      todayStr(),
      nowMs,
    ],
  );
  saveDB();

  return {
    ok: true,
    account: {
      id,
      name: safeName,
      category,
      accountType: safeAccountType,
      initialBalance: safeInitialBalance,
      currency,
      icon: safeIcon,
      excludeFromTotal: safeExclude === 1,
      linkedBankId: safeLinkedBankId,
      overseasFeeRate: safeOverseasFeeRate,
      statementClosingDay: safeClosingDay,
      isActive: safeActive === 1,
      updatedAt: nowMs,
    },
  };
}

// ── 帳戶更新／刪除（與站內 PUT/PATCH/DELETE /api/accounts/{id} 共用）──

export interface UpdateAccountRequest extends CreateAccountRequest {
  expectedUpdatedAt?: number | string | null;
  expected_updated_at?: number | string | null;
}

export type UpdateAccountResult =
  | { ok: true; account: CreatedAccount & { updatedAt: number } }
  | { ok: false; status: number; body: Record<string, unknown> };

export type DeleteAccountResult =
  | { ok: true }
  | { ok: false; status: number; body: Record<string, unknown> };

interface ExistingAccountRow {
  id: string;
  name: string;
  category: string | null;
  account_type: string;
  initial_balance: number;
  currency: string | null;
  icon: string | null;
  exclude_from_total: number | null;
  linked_bank_id: string | null;
  overseas_fee_rate: number | null;
  statement_closing_day: number | null;
  is_active: number | null;
  updated_at: string | number | null;
}

function getOwnedAccountRow(userId: string, id: string): ExistingAccountRow | null {
  return queryOne('SELECT * FROM accounts WHERE id = ? AND user_id = ?', [
    id,
    userId,
  ]) as ExistingAccountRow | null;
}

function toCreatedAccount(row: ExistingAccountRow): CreatedAccount & { updatedAt: number } {
  const category = toAccountCategory(row.category, row.account_type);
  return {
    id: String(row.id),
    name: String(row.name),
    category,
    accountType: String(row.account_type),
    initialBalance: Number(row.initial_balance) || 0,
    currency: normalizeCurrency(row.currency),
    icon: normalizeAccountIcon(row.icon),
    excludeFromTotal: Number(row.exclude_from_total) === 1,
    linkedBankId: row.linked_bank_id || null,
    overseasFeeRate: row.overseas_fee_rate == null ? null : Number(row.overseas_fee_rate),
    statementClosingDay:
      category === 'credit_card' ? normalizeStatementClosingDay(row.statement_closing_day) : null,
    isActive: Number(row.is_active) !== 0,
    updatedAt: Number(row.updated_at) || 0,
  };
}

function checkOptimisticLock(
  id: string,
  expectedUpdatedAt: unknown,
): { status: number; body: Record<string, unknown> } | null {
  if (expectedUpdatedAt == null) return null;
  try {
    assertOptimisticLock('accounts', 'id', id, expectedUpdatedAt);
    return null;
  } catch (e) {
    return lockErrorBody(e);
  }
}

/**
 * 更新帳戶（部分欄位語意與站內一致）：未提供欄位沿用現值；信用卡才可停用
 * （isActive=false）與設定扣款銀行／海外手續費率／結帳日，非信用卡一律
 * 清空該等欄位且強制啟用；已有交易時不可變更幣別（422 CurrencyLocked）；
 * 證券帳戶改為非證券前須先移除現股當沖交易。expectedUpdatedAt 為樂觀鎖。
 */
export function updateAccount(
  userId: string,
  id: string,
  body: UpdateAccountRequest,
): UpdateAccountResult {
  const existing = getOwnedAccountRow(userId, id);
  if (!existing) {
    return { ok: false, status: 404, body: { error: '資源不存在或無權限', code: 'NotFound' } };
  }

  const lockFailure = checkOptimisticLock(
    id,
    body.expectedUpdatedAt ?? body.expected_updated_at,
  );
  if (lockFailure) return { ok: false, ...lockFailure };

  const newCurrency =
    body.currency === undefined
      ? normalizeCurrency(existing.currency)
      : normalizeCurrency(body.currency);
  const safeIcon =
    body.icon === undefined
      ? normalizeAccountIcon(existing.icon)
      : normalizeAccountIcon(body.icon);
  const safeName = String(body.name === undefined ? existing.name : body.name).trim();
  if (safeName.length < 1 || safeName.length > 64) {
    return failure(400, {
      error: '名稱必須為 1~64 字元',
      code: 'ValidationError',
      field: 'name',
    }) as UpdateAccountResult;
  }
  const category =
    body.category === undefined && body.accountType === undefined
      ? toAccountCategory(existing.category, existing.account_type)
      : toAccountCategory(body.category, body.accountType);
  const safeAccountType = accountTypeFromCategory(category);
  if (category !== 'securities') {
    const linkedDayTrade = queryOne(
      'SELECT id FROM stock_transactions WHERE user_id = ? AND account_id = ? AND day_trade = 1 LIMIT 1',
      [userId, id],
    );
    if (linkedDayTrade) {
      return {
        ok: false,
        status: 400,
        body: { error: '此帳戶仍有現股當沖交易，請先移除相關當沖標記後再變更帳戶類型' },
      };
    }
  }
  const safeExclude =
    body.excludeFromTotal === undefined
      ? Number(existing.exclude_from_total)
        ? 1
        : 0
      : body.excludeFromTotal
        ? 1
        : 0;
  const safeActive =
    category === 'credit_card'
      ? body.isActive === undefined
        ? existing.is_active === 0
          ? 0
          : 1
        : body.isActive
          ? 1
          : 0
      : 1;

  if (newCurrency && newCurrency !== normalizeCurrency(existing.currency)) {
    const refCount =
      Number(
        (queryOne(
          'SELECT COUNT(*) AS c FROM transactions WHERE (account_id = ? OR transfer_to_account_id = ?) AND user_id = ?',
          [id, id, userId],
        ) as { c: number } | null)?.c,
      ) || 0;
    if (refCount > 0) {
      return {
        ok: false,
        status: 422,
        body: {
          error: '此帳戶已有交易紀錄，無法變更幣別；如需不同幣別請新增帳戶',
          code: 'CurrencyLocked',
          referenceCount: refCount,
        },
      };
    }
  }

  let safeOverseasFeeRate = category === 'credit_card' ? existing.overseas_fee_rate : null;
  if (body.overseasFeeRate !== undefined && category === 'credit_card') {
    if (body.overseasFeeRate == null || body.overseasFeeRate === '') {
      safeOverseasFeeRate = null;
    } else {
      const v = Number(body.overseasFeeRate);
      if (!Number.isFinite(v) || v < 0 || v > 100) {
        return failure(400, {
          error: '海外手續費率須為 0~100（百分比）',
          code: 'ValidationError',
          field: 'overseasFeeRate',
        }) as UpdateAccountResult;
      }
      safeOverseasFeeRate = Math.round(v * 100) / 100;
    }
  }

  let safeLinkedBankId: string | null =
    category === 'credit_card' ? existing.linked_bank_id || null : null;
  if (category === 'credit_card' && body.linkedBankId !== undefined) {
    if (body.linkedBankId == null || body.linkedBankId === '') {
      safeLinkedBankId = null;
    } else {
      const bankAcc = queryOne(
        "SELECT id FROM accounts WHERE id = ? AND user_id = ? AND (category = 'bank' OR account_type = '銀行')",
        [body.linkedBankId, userId],
      );
      if (!bankAcc) {
        return { ok: false, status: 400, body: { error: '指定的銀行帳戶不存在' } };
      }
      safeLinkedBankId = String(body.linkedBankId);
    }
  }

  // 結帳日：非信用卡一律清空；信用卡時，有帶值才更新（空字串視為清除），未帶則維持原值。
  let safeClosingDay = existing.statement_closing_day ?? null;
  if (category !== 'credit_card') {
    safeClosingDay = null;
  } else if (body.statementClosingDay !== undefined) {
    if (body.statementClosingDay == null || body.statementClosingDay === '') {
      safeClosingDay = null;
    } else {
      const d = normalizeStatementClosingDay(body.statementClosingDay);
      if (d == null) {
        return failure(400, {
          error: '結帳日須為 1~31',
          code: 'ValidationError',
          field: 'statementClosingDay',
        }) as UpdateAccountResult;
      }
      safeClosingDay = d;
    }
  }

  let safeInitialBalance = Number(existing.initial_balance) || 0;
  if (body.initialBalance !== undefined) {
    const parsedInitialBalance = Number(body.initialBalance);
    if (!Number.isFinite(parsedInitialBalance)) {
      return failure(400, {
        error: '初始餘額必須為有限數值',
        code: 'ValidationError',
        field: 'initialBalance',
      }) as UpdateAccountResult;
    }
    safeInitialBalance = Math.round(parsedInitialBalance);
  }

  const nowMs = Date.now();
  getDB().run(
    'UPDATE accounts SET name = ?, category = ?, initial_balance = ?, icon = ?, currency = ?, account_type = ?, exclude_from_total = ?, linked_bank_id = ?, overseas_fee_rate = ?, statement_closing_day = ?, is_active = ?, updated_at = ? WHERE id = ? AND user_id = ?',
    [
      safeName,
      category,
      safeInitialBalance,
      safeIcon,
      newCurrency,
      safeAccountType,
      safeExclude,
      safeLinkedBankId,
      safeOverseasFeeRate,
      safeClosingDay,
      safeActive,
      nowMs,
      id,
      userId,
    ],
  );
  saveDB();
  const updated = getOwnedAccountRow(userId, id);
  if (!updated) {
    return { ok: false, status: 404, body: { error: '資源不存在或無權限', code: 'NotFound' } };
  }
  return { ok: true, account: toCreatedAccount(updated) };
}

/**
 * 刪除帳戶（站內既有語意）：至少保留一個帳戶；已有交易引用時拒絕
 * （422 AccountInUse，須先批次移動或刪除交易）；有現股當沖交易時拒絕；
 * 刪除時解除其他信用卡對此帳戶的扣款連結。expectedUpdatedAt 為樂觀鎖。
 */
export function deleteAccount(
  userId: string,
  id: string,
  expectedUpdatedAt?: unknown,
): DeleteAccountResult {
  const existing = getOwnedAccountRow(userId, id);
  if (!existing) {
    return { ok: false, status: 404, body: { error: '資源不存在或無權限', code: 'NotFound' } };
  }

  const lockFailure = checkOptimisticLock(id, expectedUpdatedAt);
  if (lockFailure) return { ok: false, ...lockFailure };

  const count =
    Number(
      (queryOne('SELECT COUNT(*) as cnt FROM accounts WHERE user_id = ?', [userId]) as {
        cnt: number;
      } | null)?.cnt,
    ) || 0;
  if (count <= 1) {
    return { ok: false, status: 400, body: { error: '至少需保留一個帳戶' } };
  }

  const refCount =
    Number(
      (queryOne(
        'SELECT COUNT(*) AS c FROM transactions WHERE (account_id = ? OR transfer_to_account_id = ?) AND user_id = ?',
        [id, id, userId],
      ) as { c: number } | null)?.c,
    ) || 0;
  if (refCount > 0) {
    return {
      ok: false,
      status: 422,
      body: {
        error: `請先處理該帳戶上的 ${refCount} 筆交易（可批次移到其他帳戶或刪除）`,
        code: 'AccountInUse',
        referenceCount: refCount,
      },
    };
  }
  const linkedDayTrade = queryOne(
    'SELECT id FROM stock_transactions WHERE user_id = ? AND account_id = ? AND day_trade = 1 LIMIT 1',
    [userId, id],
  );
  if (linkedDayTrade) {
    return {
      ok: false,
      status: 400,
      body: { error: '此帳戶仍有現股當沖交易，請先移除相關當沖標記後再刪除帳戶' },
    };
  }

  const db = getDB();
  db.run('UPDATE accounts SET linked_bank_id = NULL WHERE linked_bank_id = ? AND user_id = ?', [
    id,
    userId,
  ]);
  db.run('DELETE FROM accounts WHERE id = ? AND user_id = ?', [id, userId]);
  saveDB();
  return { ok: true };
}
