/**
 * 比對「帳上現在的內容」和「要送出的內容」是不是同一筆。純函式，表單和離線佇列共用。
 * 伺服器認得識別碼時只會回報「已經有這一筆」，不會說內容一不一樣，所以要自己核對。
 */
type Fields = Record<string, unknown>;

const text = (value: unknown) => (value == null ? '' : String(value));
const near = (a: unknown, b: unknown, gap: number) => Math.abs(Number(a) - Number(b)) < gap;
const amountOf = (row: Fields) => Number(row.originalAmount ?? row.original_amount) || Number(row.amount);
const ids = (value: unknown) => (Array.isArray(value) ? value.map((item) => (typeof item === 'object' && item ? text((item as Fields).id) : text(item))).sort().join() : '');

/** 把帳上的一筆換成送出時的樣子，之後就能拿來比對。 */
export function contentOf(row: Fields): Fields {
  return {
    type: row.type, date: row.date, amount: amountOf(row), currency: text(row.currency).toUpperCase() || 'TWD',
    categoryId: row.categoryId ?? null, accountId: row.accountId ?? null, note: text(row.note),
    excludeFromStats: !!row.excludeFromStats, tagIds: Array.isArray(row.tags) ? row.tags.map((tag: Fields) => tag.id) : [],
    ...(Number(row.fxRate) > 0 ? { fxRate: Number(row.fxRate) } : {}),
  };
}

/**
 * row 是 GET /api/transactions/:id 的內容，body 是要送出的內容。
 * row.fxFee 與 body.fxFee 都是數字時才比手續費；帳上的手續費是另一筆，要由呼叫端先查好。
 */
export function matchesBooked(row: Fields, body: Fields): boolean {
  if (!near(amountOf(row), body.originalAmount ?? body.amount, 0.005) || row.date !== body.date) return false;
  if (body.fromAccountId) {
    // 沒寫備註的轉帳，伺服器會寫成「轉帳」。
    return row.type === 'transfer_out' && row.accountId === body.fromAccountId && row.toAccountId === body.toAccountId
      && text(row.note) === (text(body.note) || '轉帳');
  }
  return row.type === body.type
    && (text(row.currency).toUpperCase() || 'TWD') === (text(body.currency).toUpperCase() || 'TWD')
    && text(row.categoryId) === text(body.categoryId) && text(row.accountId) === text(body.accountId)
    && text(row.note) === text(body.note) && !!row.excludeFromStats === !!body.excludeFromStats
    && ids(row.tags) === ids(body.tagIds)
    && (body.fxRate === undefined || near(row.fxRate, body.fxRate, 1e-6))
    && (typeof row.fxFee !== 'number' || typeof body.fxFee !== 'number' || near(row.fxFee, body.fxFee, 0.5));
}

type Reply = { id?: string; inserted?: boolean; fxFee?: number; transferOut?: Fields } | null | undefined;

/** 新增之後那一筆的識別碼。轉帳用轉出的那一筆。沒有就代表這不是我們伺服器的回應。 */
export const bookedId = (reply: Reply) => text(reply?.transferOut?.id ?? reply?.id);

/** 這次送出的內容是不是剛剛才記下來的。不確定時是 false，要再讀帳上的內容核對。 */
export function justInserted(reply: Reply, body: Fields): boolean {
  if (!body.fromAccountId) return reply?.inserted !== false;
  // 轉帳的回應沒有說是不是重送，內容完全一樣才算。
  const out = reply?.transferOut;
  return !!out && out.accountId === body.fromAccountId && out.toAccountId === body.toAccountId && out.date === body.date && near(out.amount, body.amount, 0.005);
}
