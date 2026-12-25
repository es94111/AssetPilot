import { currencyDecimals } from '@/lib/amountExpression';
import { round2, type Account } from '../model';

export interface AccountValues {
  name: string;
  category: string;
  currency: string;
  /** 畫面上的文字。信用卡寫的是「欠多少」，送出時才換成負數。 */
  initial: string;
  linkedBankId: string;
  fee: string;
  closingDay: string;
  excludeFromTotal: boolean;
}
export type AccountField = 'name' | 'currency' | 'initial' | 'fee';

export const emptyValues = (currency: string, category = 'bank'): AccountValues => ({ name: '', category, currency, initial: '', linkedBankId: '', fee: '', closingDay: '', excludeFromTotal: false });

const signed = (category: string, value: number) => (category === 'credit_card' ? -value : value) + 0;

export function valuesOf(account: Account): AccountValues {
  const text = (value: number | null) => (value === null || value === undefined ? '' : String(Number(value)));
  return {
    name: account.name, category: account.category, currency: account.currency, initial: String(signed(account.category, Number(account.initialBalance) || 0)),
    linkedBankId: account.linkedBankId ?? '', fee: text(account.overseasFeeRate), closingDay: text(account.statementClosingDay), excludeFromTotal: account.excludeFromTotal,
  };
}

const numberOf = (text: string) => Number(text.replaceAll(',', '').replace('−', '-').trim() || 0);

/** 第一個有問題的欄位，回傳文字的名稱。期初餘額的小數位數和幣別相同（台幣、日圓、韓元是整數，其他兩位），多的先擋下，存進去的才和畫面相同。 */
export function problemOf(values: AccountValues, before?: AccountValues): { field: AccountField; text: string } | null {
  const name = values.name.trim();
  if (!name) return { field: 'name', text: 'ui.accounts.form.nameMissing' };
  if ([...name].length > 64) return { field: 'name', text: 'ui.accounts.form.nameLong' };
  if (!/^[A-Z]{3}$/.test(values.currency)) return { field: 'currency', text: 'ui.accounts.form.currencyBad' };
  if (!before || values.initial !== before.initial || values.currency !== before.currency) {
    const initial = numberOf(values.initial);
    if (!Number.isFinite(initial)) return { field: 'initial', text: 'ui.accounts.form.initialBad' };
    if (currencyDecimals(values.currency) === 0 && !Number.isInteger(initial)) return { field: 'initial', text: 'ui.accounts.form.initialWhole' };
    if (round2(initial) !== initial) return { field: 'initial', text: 'ui.accounts.repay.amountCents' };
  }
  if (values.category === 'credit_card' && values.fee.trim()) {
    const fee = numberOf(values.fee);
    if (!(fee >= 0 && fee <= 100)) return { field: 'fee', text: 'ui.accounts.form.feeBad' };
  }
  return null;
}

/**
 * 送給伺服器的內容。修改時只送改過的：舊資料的期初餘額可能有小數，沒動它就不能順便改掉。
 * 類型改變時正負號的意思不同，期初餘額要一起送。
 */
export function bodyOf(values: AccountValues, before?: AccountValues): Record<string, unknown> {
  const card = values.category === 'credit_card';
  const all: Record<string, unknown> = {
    name: values.name.trim(), category: values.category, currency: values.currency, initialBalance: signed(values.category, numberOf(values.initial)), excludeFromTotal: values.excludeFromTotal,
    ...(card && {
      linkedBankId: values.linkedBankId || null,
      overseasFeeRate: values.fee.trim() ? numberOf(values.fee) : null,
      statementClosingDay: values.closingDay ? Number(values.closingDay) : null,
    }),
  };
  if (!before) return all;
  const old = bodyOf(before);
  return Object.fromEntries(Object.entries(all).filter(([key, value]) => old[key] !== value));
}

/** 帳上的內容是不是已經和要存的一樣。沒收到回應時用它判斷有沒有存好。 */
export function isSaved(account: Account, values: AccountValues) {
  return Object.keys(bodyOf(values, valuesOf(account))).length === 0;
}
