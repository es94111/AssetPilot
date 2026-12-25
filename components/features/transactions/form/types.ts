import type { CreateAttempt } from './createTransaction';

export type FormType = 'expense' | 'income' | 'transfer';

export interface TransactionFormInitial {
  /** edit：要改的那一筆。create：照這一筆再記一次，日期是今天。 */
  transaction?: any;
  /** YYYY-MM-DD，格式不對時用今天。 */
  date?: string;
  type?: FormType;
}

export interface FormAccount {
  id: string;
  name: string;
  currency?: string;
  category?: string;
  balance?: number;
  overseasFeeRate?: number | null;
  isActive?: boolean | number;
}

export interface FormCategory {
  id: string;
  name: string;
  type: string;
  parentId?: string | null;
  color?: string | null;
}

export interface FormTag {
  id: string;
  name: string;
  color?: string;
  isActive: boolean;
}

export interface FormValues {
  type: FormType;
  /** 沒有千分位的算式，例如 85+35。 */
  amount: string;
  currency: string;
  categoryId: string;
  /** 使用者自己選了「先不分類」。 */
  uncategorized: boolean;
  accountId: string;
  fromAccountId: string;
  toAccountId: string;
  date: string;
  note: string;
  tagIds: string[];
  excludeFromStats: boolean;
  fxRate: string;
  fxRateEdited: boolean;
  fxFee: string;
  fxFeeEdited: boolean;
}

export type ErrorField = 'amount' | 'category' | 'date' | 'currency' | 'from' | 'to' | 'form';
export interface FormError {
  field: ErrorField;
  message: string;
  /** 每次都不同，同一個錯誤再發生一次也會重新提醒。 */
  id: number;
}

/** 沒有存就關掉時留下來的內容。識別碼一起留，之後再存才不會變成兩筆。 */
export interface FormDraft {
  ledgerId: string;
  savedAt: number;
  values: FormValues;
  attempt: CreateAttempt;
}

/** 剛記好的一筆，用來寫提示與復原。 */
export interface SavedRecord {
  id: string;
  ledgerId: string;
  /** 有值時，那一筆後來又被改過就不刪。 */
  updatedAt?: number;
  type: FormType;
  title: string;
  /** 十進位文字，沒有千分位。 */
  amount: string;
  currency: string;
  date: string;
  /** 算進今天的支出。 */
  counted: boolean;
}

export const isTransferRow = (type: unknown) => type === 'transfer_in' || type === 'transfer_out';
export const accountCurrency = (account?: FormAccount | null) => String(account?.currency || 'TWD').toUpperCase();
/** 停用的信用卡不能新增支出，伺服器也會擋。 */
export const isDisabledCard = (account: FormAccount) =>
  account.category === 'credit_card' && (account.isActive === false || account.isActive === 0);
