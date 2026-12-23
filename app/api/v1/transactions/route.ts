// app/api/v1/transactions/route.ts — API Token 認證的公開交易端點（issue #258）
//
// GET  → 列出交易（需 transactions:read）
// POST → 新增交易（需 transactions:write），並會觸發 transaction.created Webhook
//
// 與站內 /api/transactions 共用相同的寫入核心與換算邏輯，差別只在認證方式
// （Authorization: Bearer ap_api_…）與回應欄位（對外穩定欄位，不含內部 AI 旗標）。
import { NextRequest, NextResponse } from 'next/server';
import { queryAll, queryOne } from '../../../../lib/db';
import { convertToTwd, resolveOverseasFee } from '../../../../lib/accountHelpers';
import { todayInUserTz, isValidIsoDate } from '../../../../lib/userTime';
import { computeTwdAmount } from '../../../../lib/moneyDecimal';
import { insertIncomeExpenseTransaction } from '../../../../lib/transactionWriteCore';
import { emitTransactionEvent } from '../../../../lib/transactionWebhooks';
import { resolveLedgerScope, withTokenLedgerAudit } from '../../../../lib/ledgerScope';
import {
  requireApiToken,
  jsonNoStore,
  readRequestedLedgerId,
  readJsonBody,
  ledgerScopeError,
} from '../../../../lib/apiTokenRequestAuth';
import {
  serializeV1Transaction,
  encodeV1TransactionCursor,
  decodeV1TransactionCursor,
  type V1TransactionRow,
} from '../../../../lib/v1Transactions';

const TRANSACTION_TYPES = new Set(['income', 'expense']);
const MAX_ITEMS = 200;

const LIST_PARAMS = [
  'dateFrom', 'dateTo', 'type', 'limit', 'cursor',
  'categoryId', 'accountId', 'uncategorized', 'q',
] as const;
const MAX_FILTER_ID_LENGTH = 128;
const MAX_KEYWORD_LENGTH = 200;

function listValidationError(error: string, field: string) {
  return jsonNoStore({ error, code: 'ValidationError', field }, { status: 400 });
}

/** LIKE 萬用字元跳脫，讓 q 以字面子字串比對（與站內關鍵字搜尋相同語意，但 %／_ 不作萬用）。 */
function escapeLikeKeyword(keyword: string): string {
  return keyword.replace(/[\\%_]/g, (ch) => `\\${ch}`);
}

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, 'transactions:read');
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  for (const name of LIST_PARAMS) {
    if (searchParams.getAll(name).length > 1) {
      return listValidationError(`${name} 不可重複傳遞`, name);
    }
  }
  const dateFrom = String(searchParams.get('dateFrom') || '').trim();
  const dateTo = String(searchParams.get('dateTo') || '').trim();
  const type = String(searchParams.get('type') || '').trim();
  const categoryId = String(searchParams.get('categoryId') || '').trim();
  const accountId = String(searchParams.get('accountId') || '').trim();
  const uncategorizedRaw = String(searchParams.get('uncategorized') || '').trim();
  const keyword = String(searchParams.get('q') || '').trim();
  const cursorRaw = String(searchParams.get('cursor') || '').trim();

  // limit：未提供預設 50；提供時必須為正整數（超過上限 200 仍比照既有行為夾至 200）。
  let limit = 50;
  const limitParam = searchParams.get('limit');
  if (limitParam != null && limitParam.trim() !== '') {
    if (!/^\d+$/.test(limitParam.trim())) {
      return listValidationError('limit 必須為正整數', 'limit');
    }
    const parsedLimit = Number(limitParam.trim());
    if (!Number.isSafeInteger(parsedLimit) || parsedLimit <= 0) {
      return listValidationError('limit 必須為正整數', 'limit');
    }
    limit = Math.min(parsedLimit, MAX_ITEMS);
  }

  if (dateFrom && !isValidIsoDate(dateFrom)) {
    return listValidationError('dateFrom 格式無效', 'dateFrom');
  }
  if (dateTo && !isValidIsoDate(dateTo)) {
    return listValidationError('dateTo 格式無效', 'dateTo');
  }
  if (dateFrom && dateTo && dateFrom > dateTo) {
    return listValidationError('dateFrom 不可晚於 dateTo', 'dateTo');
  }
  if (type && !TRANSACTION_TYPES.has(type)) {
    return listValidationError('type 必須為 income 或 expense', 'type');
  }
  if (categoryId.length > MAX_FILTER_ID_LENGTH) {
    return listValidationError('categoryId 格式無效', 'categoryId');
  }
  if (accountId.length > MAX_FILTER_ID_LENGTH) {
    return listValidationError('accountId 格式無效', 'accountId');
  }
  if (uncategorizedRaw && uncategorizedRaw !== 'true' && uncategorizedRaw !== 'false') {
    return listValidationError('uncategorized 必須為 true 或 false', 'uncategorized');
  }
  const uncategorized = uncategorizedRaw === 'true';
  if (uncategorized && categoryId) {
    return listValidationError('categoryId 與 uncategorized=true 不可同時使用', 'uncategorized');
  }
  if (keyword.length > MAX_KEYWORD_LENGTH) {
    return listValidationError(`q 長度不可超過 ${MAX_KEYWORD_LENGTH} 字`, 'q');
  }
  const cursor = cursorRaw ? decodeV1TransactionCursor(cursorRaw) : null;
  if (cursorRaw && !cursor) {
    return listValidationError('cursor 格式無效', 'cursor');
  }

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request),
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  // 僅回傳一般收支（排除自動產生的手續費副交易與轉帳腳），與對外語意一致。
  let where = "t.user_id = ? AND t.type IN ('income', 'expense') AND COALESCE(t.is_fx_fee, 0) = 0";
  const params: Array<string | number | null> = [scope.dataOwnerId];
  if (dateFrom) { where += ' AND t.date >= ?'; params.push(dateFrom); }
  if (dateTo) { where += ' AND t.date <= ?'; params.push(dateTo); }
  if (type) { where += ' AND t.type = ?'; params.push(type); }
  if (uncategorized) {
    where += " AND (t.category_id IS NULL OR t.category_id = '')";
  } else if (categoryId) {
    // 與站內清單相同：傳入父分類時一併涵蓋其子分類；傳入子分類即精確比對該子分類。
    const children = queryAll(
      'SELECT id FROM categories WHERE user_id = ? AND parent_id = ?',
      [scope.dataOwnerId, categoryId],
    ) as unknown as Array<{ id: string }>;
    const ids = [categoryId, ...children.map((child) => String(child.id))];
    where += ` AND t.category_id IN (${ids.map(() => '?').join(',')})`;
    params.push(...ids);
  }
  if (accountId) { where += ' AND t.account_id = ?'; params.push(accountId); }
  if (keyword) {
    // 與站內關鍵字搜尋相同：不分大小寫比對備註子字串。
    where += " AND LOWER(t.note) LIKE LOWER(?) ESCAPE '\\'";
    params.push(`%${escapeLikeKeyword(keyword)}%`);
  }

  const totalRow = queryOne(
    `SELECT COUNT(*) AS cnt FROM transactions t WHERE ${where}`,
    params,
  ) as unknown as { cnt: number | string } | null;
  const total = Number(totalRow?.cnt) || 0;

  // cursor 分頁：排序鍵 (date, created_at, id) 全降冪，游標指向上一頁最後一筆，
  // 下一頁取嚴格小於該鍵者，保證不重不漏（同日同毫秒以 id 決勝）。
  let pageWhere = where;
  const pageParams: Array<string | number | null> = [...params];
  if (cursor) {
    pageWhere += ' AND (t.date, COALESCE(t.created_at, 0), t.id) < (?, ?, ?)';
    pageParams.push(cursor.date, cursor.createdAt, cursor.id);
  }
  const rows = queryAll(
    `SELECT t.id, t.type, t.amount, t.currency, t.original_amount, t.twd_amount, t.date,
            t.category_id, t.account_id, t.note, t.exclude_from_stats, t.created_at, t.updated_at
       FROM transactions t
      WHERE ${pageWhere}
      ORDER BY t.date DESC, COALESCE(t.created_at, 0) DESC, t.id DESC
      LIMIT ?`,
    [...pageParams, limit + 1],
  ) as unknown as V1TransactionRow[];

  const hasMore = rows.length > limit;
  const pageRows = hasMore ? rows.slice(0, limit) : rows;
  const nextCursor = hasMore ? encodeV1TransactionCursor(pageRows[pageRows.length - 1]) : null;

  return jsonNoStore({
    transactions: pageRows.map(serializeV1Transaction),
    total,
    nextCursor,
  });
}

async function handlePOST(request: NextRequest) {
  const auth = requireApiToken(request, 'transactions:write');
  if (auth instanceof NextResponse) return auth;

  // 嚴格 body 解析：64KB 上限、必須為 JSON 物件（見 readJsonBody）。
  const parsed = await readJsonBody<{
    type?: string;
    amount?: unknown;
    originalAmount?: unknown;
    currency?: string;
    fxRate?: number | string | null;
    fxFee?: number | string | null;
    date?: string;
    categoryId?: string | null;
    accountId?: string | null;
    note?: string;
    excludeFromStats?: boolean;
    ledgerId?: string;
  }>(request);
  if (!parsed.ok) return parsed.response;
  const body = parsed.body;

  const type = String(body?.type || '');
  if (!TRANSACTION_TYPES.has(type)) {
    return jsonNoStore({ error: 'type 必須為 income 或 expense', code: 'ValidationError' }, { status: 400 });
  }

  const scope = resolveLedgerScope({
    userId: auth.userId,
    ledgerId: readRequestedLedgerId(request, body),
    write: true,
  });
  if (!scope.ok) return ledgerScopeError(scope.reason);

  const userTimezone = scope.timezone || 'Asia/Taipei';
  const rawDate = body?.date;
  const date = rawDate == null || String(rawDate).trim() === ''
    ? todayInUserTz(userTimezone)
    : String(rawDate).trim();
  if (!isValidIsoDate(date)) {
    return jsonNoStore({ error: '日期格式無效', code: 'ValidationError', field: 'date' }, { status: 400 });
  }

  const numAmt = Number(body.originalAmount ?? body.amount);
  if (!Number.isFinite(numAmt) || numAmt <= 0) {
    return jsonNoStore({ error: '金額必須大於 0', code: 'ValidationError', field: 'amount' }, { status: 400 });
  }

  let converted;
  try {
    converted = convertToTwd(
      Number(body.originalAmount ?? body.amount),
      body.currency || 'TWD',
      body.fxRate ?? undefined,
      scope.dataOwnerId,
    );
  } catch (e) {
    return jsonNoStore(
      { error: e instanceof Error ? e.message : '金額格式錯誤', code: 'ValidationError' },
      { status: 400 },
    );
  }

  const categoryId = body.categoryId ? String(body.categoryId) : null;
  const accountId = body.accountId ? String(body.accountId) : null;
  const note = String(body.note || '');

  // 與站內 /api/transactions 相同：分類／帳戶必須屬於呼叫者，且分類需為子分類。
  // 缺這層檢查會讓其他使用者的 id 被寫入自己的交易，並在報表中顯示他人分類名稱（issue #258 review）。
  if (categoryId) {
    const catRow = queryOne(
      'SELECT id, parent_id FROM categories WHERE id = ? AND user_id = ?',
      [categoryId, scope.dataOwnerId],
    );
    if (!catRow) {
      return jsonNoStore({ error: '分類不存在或無權限', code: 'ValidationError', field: 'categoryId' }, { status: 400 });
    }
    if (!catRow.parent_id) {
      return jsonNoStore(
        { error: '交易必須指派至子分類，不能直接掛在父分類底下', code: 'ValidationError', field: 'categoryId' },
        { status: 400 },
      );
    }
  }
  if (accountId) {
    const accRow = queryOne(
      'SELECT id, category, account_type, is_active FROM accounts WHERE id = ? AND user_id = ?',
      [accountId, scope.dataOwnerId],
    );
    if (!accRow) {
      return jsonNoStore({ error: '帳戶不存在或無權限', code: 'ValidationError', field: 'accountId' }, { status: 400 });
    }
    const isCreditCard = accRow.category === 'credit_card' || accRow.account_type === '信用卡';
    if (type === 'expense' && isCreditCard && Number(accRow.is_active) === 0) {
      return jsonNoStore({ error: '此信用卡已停用，無法新增刷卡消費', code: 'CreditCardDisabled' }, { status: 409 });
    }
  }

  // 國外刷卡手續費另存為獨立交易，故原交易 twd_amount 不含手續費（fx_fee=0）。
  const fxFee = resolveOverseasFee({
    userId: scope.dataOwnerId,
    accountId,
    currency: converted.currency,
    twdBase: converted.twdAmount,
    clientFxFee: body.fxFee,
  });
  const twdAmountInt = computeTwdAmount(
    Math.round(converted.originalAmount * 100) / 100,
    converted.fxRate,
    0,
  );

  let result;
  try {
    result = insertIncomeExpenseTransaction({
      userId: scope.dataOwnerId,
      type,
      twdAmount: twdAmountInt,
      currency: converted.currency,
      originalAmount: converted.originalAmount,
      fxRate: converted.fxRate,
      fxFee,
      date,
      categoryId,
      accountId,
      note,
      excludeFromStats: !!body.excludeFromStats,
    });
  } catch (e) {
    return jsonNoStore(
      { error: e instanceof Error ? e.message : '新增交易失敗', code: 'WriteFailed' },
      { status: 400 },
    );
  }

  emitTransactionEvent(scope.dataOwnerId, 'transaction.created', {
    id: result.id,
    type,
    amount: twdAmountInt,
    currency: converted.currency,
    date,
    account_id: accountId,
    category_id: categoryId,
    note,
  });

  return jsonNoStore(
    {
      transaction: {
        id: result.id,
        type,
        amount: twdAmountInt,
        currency: converted.currency,
        date,
        categoryId,
        accountId,
        note,
        excludeFromStats: !!body.excludeFromStats,
      },
    },
    { status: 201 },
  );
}

export const POST = withTokenLedgerAudit(handlePOST);
