import { contentOf, matchesBooked } from '@/lib/bookedContent';
import { ApiResponseError, apiGet, apiPut, isUncertain } from '@/lib/clientApi';

type Fields = Record<string, any>;

/** 帳上現在的內容。外幣支出的手續費另存成一筆，一起讀回來。 */
async function readBooked(id: string): Promise<Fields> {
  const row = await apiGet(`/api/transactions/${id}`);
  if (row.type !== 'expense' || String(row.currency || 'TWD') === 'TWD') return row;
  if (!row.linkedId) return { ...row, fxFee: 0 };
  try {
    const fee = await apiGet(`/api/transactions/${row.linkedId}`);
    return { ...row, fxFee: fee?.isFxFee ? Math.round(Number(fee.amount) || 0) : 0 };
  } catch (error) {
    if (error instanceof ApiResponseError && error.status === 404) return { ...row, fxFee: 0 };
    throw error;
  }
}

/**
 * 修改一筆，並保證不會蓋掉別的地方剛改好的內容。每次開啟表單用一個新的。
 * row 是打開表單時帳上的內容。
 */
export function createEditSender(row: Fields) {
  const id = String(row.id ?? '');
  let version = Number(row.updatedAt) || 0;
  /** 打開時的內容，和自己送過但沒收到回應的內容。帳上是其中一個，就代表別的地方沒有改過。 */
  let mine: Fields[] = [contentOf(row)];

  return {
    /**
     * 送出修改。別的地方改過時不送，回傳帳上現在的內容，由使用者決定要留哪一個。
     * fees：自動計算的手續費（沒有自己填時伺服器會用它），和打開時的手續費。
     */
    async send(body: Fields, fees: { auto: number; stored: number }): Promise<Fields | null> {
      const target = 'fxFee' in body ? { ...body, fxFee: body.fxFee ?? fees.auto } : body;
      for (let turn = 0; ; turn += 1) {
        try {
          await apiPut(`/api/transactions/${id}`, version ? { ...body, expectedUpdatedAt: version } : body);
          return null;
        } catch (error) {
          if (isUncertain(error)) mine.push(target);
          if (!(error instanceof ApiResponseError) || error.code !== 'OptimisticLockConflict' || turn >= 2) throw error;
        }
        const latest = await readBooked(id);
        // 上次其實有存到，只是沒收到回應。
        if (matchesBooked(latest, target)) return null;
        // 只多了照片或綁了發票，內容沒有人改，用新的版本再送一次。
        if (!mine.some((known) => matchesBooked(latest, 'fxFee' in known ? known : { ...known, fxFee: fees.stored }))) return latest;
        version = Number(latest.updatedAt) || 0;
      }
    },
    /** 使用者看過帳上現在的內容，決定用自己的蓋過去。 */
    accept(latest: Fields) {
      version = Number(latest.updatedAt) || 0;
      mine = [{ ...contentOf(latest), fxFee: latest.fxFee }];
    },
  };
}
