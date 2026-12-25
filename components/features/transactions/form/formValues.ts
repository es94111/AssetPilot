import { amountFromNumber } from '@/lib/amountExpression';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import type { CreateRequest } from './createTransaction';
import {
  accountCurrency, isDisabledCard, isTransferRow, type FormAccount, type FormType, type FormValues, type TransactionFormInitial,
} from './types';

const EMPTY: Omit<FormValues, 'date'> = {
  type: 'expense', amount: '', currency: 'TWD', categoryId: '', uncategorized: false, accountId: '',
  fromAccountId: '', toAccountId: '', note: '', tagIds: [], excludeFromStats: false,
  fxRate: '', fxRateEdited: false, fxFee: '', fxFeeEdited: false,
};

export function initialValues(mode: 'create' | 'edit', initial: TransactionFormInitial | undefined, today: string): FormValues {
  const date = isCalendarIsoDate(initial?.date) ? initial.date : today;
  const row = initial?.transaction;
  if (!row) return { ...EMPTY, date, type: initial?.type ?? 'expense' };
  const type: FormType = isTransferRow(row.type) ? 'transfer' : row.type === 'income' ? 'income' : 'expense';
  const accountId = row.accountId || row.account_id || '';
  const categoryId = row.categoryId || row.category_id || '';
  const values: FormValues = {
    ...EMPTY, type, accountId, categoryId,
    amount: amountFromNumber(row.originalAmount ?? row.amount),
    currency: String(row.currency || 'TWD').toUpperCase(),
    fromAccountId: row.type === 'transfer_out' ? accountId : '',
    toAccountId: row.type === 'transfer_in' ? accountId : '',
    note: row.note || '',
    tagIds: Array.isArray(row.tags) ? row.tags.map((tag: { id: string }) => tag.id) : [],
    excludeFromStats: !!(row.excludeFromStats ?? row.exclude_from_stats),
    date,
  };
  // 再記一次時，匯率與手續費用當天的，停用的標籤不帶過來。
  if (mode === 'create') {
    const stopped = new Set((row.tags ?? []).filter((tag: { isActive?: boolean }) => tag.isActive === false).map((tag: { id: string }) => tag.id));
    return { ...values, tagIds: values.tagIds.filter((id) => !stopped.has(id)) };
  }
  return {
    ...values,
    date: row.date || today,
    // 本來就沒有分類的，只改金額也要能存。
    uncategorized: !categoryId,
    fxRate: row.fxRate ? String(row.fxRate) : '',
    fxRateEdited: !!row.fxRate,
    fxFee: Number(row.fxFee) > 0 ? String(Math.round(Number(row.fxFee))) : '',
    fxFeeEdited: Number(row.fxFee) > 0,
  };
}

const usable = (account: FormAccount | undefined, type: FormType) => !!account && !(type === 'expense' && isDisabledCard(account));

/**
 * 新增時預設的帳戶：最近用的，再來是預設幣別的第一個。
 * 最近用的是外幣帳戶時不帶入，否則打 120 會變成 120 美元。
 */
export function defaultAccount(accounts: FormAccount[], defaultCurrency: string, recent: string | undefined, type: FormType) {
  const last = accounts.find((account) => account.id === recent);
  if (usable(last, type) && accountCurrency(last) === defaultCurrency) return last;
  const open = accounts.filter((account) => usable(account, type));
  return open.find((account) => accountCurrency(account) === defaultCurrency) ?? open[0];
}

/** 選了分類後改用這個分類上次的帳戶。幣別不同就不換，金額的意思才不會變。 */
export function accountForCategory(accounts: FormAccount[], remembered: string | undefined, values: FormValues) {
  const account = accounts.find((item) => item.id === remembered);
  return usable(account, values.type) && accountCurrency(account) === values.currency ? account : undefined;
}

/** 組出要送出的內容。amount 是算好的十進位文字。 */
export function buildRequest(values: FormValues, amount: number, feeApplies: boolean): CreateRequest {
  if (values.type === 'transfer') {
    return {
      url: '/api/transactions/transfer',
      body: { date: values.date, amount, fromAccountId: values.fromAccountId, toAccountId: values.toAccountId, note: values.note },
    };
  }
  const foreign = values.currency !== 'TWD';
  return {
    url: '/api/transactions',
    body: {
      date: values.date,
      type: values.type,
      amount,
      categoryId: values.categoryId || null,
      accountId: values.accountId || null,
      note: values.note,
      excludeFromStats: values.excludeFromStats,
      tagIds: values.tagIds,
      currency: values.currency,
      ...(foreign ? { originalAmount: amount } : {}),
      ...(foreign && Number(values.fxRate) > 0 ? { fxRate: Number(values.fxRate) } : {}),
      // 清空手續費是要照費率重新計算，要明確送 null；沒有送時伺服器會保留原本的。
      ...(feeApplies ? { fxFee: values.fxFee !== '' ? Math.max(0, Number(values.fxFee) || 0) : null } : {}),
    },
  };
}
