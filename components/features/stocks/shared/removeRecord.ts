import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import type { LedgerApi } from './ledgerApi';
import type { Dividend, Trade } from './model';
import { DIVIDEND_KEYS, sameRecord, TRADE_KEYS } from './tradeDraft';

/** 刪除或修改以前先看伺服器上的內容：別處改過就停下來，已經刪掉的當成刪好了。 */
export async function checkedRemove<T extends { id: string }>({ api, list, url, record, keys, changed }: {
  api: LedgerApi; list: string; url: string; record: T; keys: readonly (keyof T)[]; /** 別處改過時的說明。 */ changed: string;
}) {
  const now = (await api.list<T>(list)).find((item) => item.id === record.id);
  if (!now) return { ok: true };
  if (!sameRecord(now, record, keys)) {
    notifyDataChanged('stocks');
    throw new ApiResponseError(409, changed);
  }
  return api.remove(url);
}

export const removeTrade = (api: LedgerApi, trade: Trade, changed: string) =>
  checkedRemove({ api, list: `/api/stock-transactions?stockId=${encodeURIComponent(trade.stock_id)}`, url: `/api/stock-transactions/${trade.id}`, record: trade, keys: TRADE_KEYS, changed });
export const removeDividend = (api: LedgerApi, dividend: Dividend, changed: string) =>
  checkedRemove({ api, list: `/api/stock-dividends?stockId=${encodeURIComponent(dividend.stock_id)}`, url: `/api/stock-dividends/${dividend.id}`, record: dividend, keys: DIVIDEND_KEYS, changed });
