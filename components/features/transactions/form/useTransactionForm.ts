import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { orderAccounts } from '@/lib/accountOrder';
import { currencyDecimals, evaluateAmount, normalizeAmount } from '@/lib/amountExpression';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { arrangeCategories, selectableCategories } from '@/lib/quickCategories';
import { boundUserId } from '@/lib/clientOfflineQueue';
import { readTransactionDraft, removeTransactionDraft, writeTransactionDraft } from '@/lib/transactionDraft';
import { partsInTz, todayInUserTz } from '@/lib/userTime';
import { accountForCategory, defaultAccount, initialValues } from './formValues';
import {
  accountCurrency, type ErrorField, type FormDraft, type FormError, type FormType, type FormValues, type TransactionFormInitial,
} from './types';
import { useExchange } from './useExchange';
import { useFormData, useHabits } from './useFormData';
import { useReceipt, type ScannedField } from './useReceipt';
import { useSuggestions } from './useSuggestions';

/** 沒存就關掉時的照片。存不進瀏覽器，只在這次開啟期間留著。 */
let draftPhotos: { savedAt: number; files: File[] } | null = null;

export interface FormOptions {
  mode: 'create' | 'edit';
  initial?: TransactionFormInitial;
}

/** 記一筆與編輯的內容和規則，不含送出。電腦和手機的版面共用。 */
export function useTransactionForm({ mode, initial }: FormOptions) {
  const { t } = useT();
  const { user } = useCurrentUser();
  const { activeId, timezone } = useActiveLedger();
  /** 打開表單時是哪一本帳。沒記完的內容屬於那一本：換帳本時頁面會重新載入，那一刻 activeId 已經是別本了。 */
  const [openedIn] = useState(activeId);
  const edit = mode === 'edit';
  const today = todayInUserTz(timezone);
  const [values, setRawValues] = useState(() => initialValues(mode, initial, today));
  /** 正在儲存。畫面上的欄位也鎖住了，這裡再擋一次：晚回來的匯率、辨識結果，和從別的視窗按到的選項。 */
  const locked = useRef(false);
  const setValues = useCallback<typeof setRawValues>((next) => { if (!locked.current) setRawValues(next); }, []);
  const { data: found, status, retry, settled } = useFormData(user?.id ?? null, activeId);
  const { habits, shops, accountUses } = useHabits(user?.id ?? null, activeId, timezone, !edit);
  /** 帳戶常用的在前面，選單和預設帳戶都照這個順序。 */
  const data = useMemo(() => ({ ...found, accounts: orderAccounts(found.accounts, accountUses) }), [found, accountUses]);
  const [error, setError] = useState<FormError | null>(null);
  /** 幣別跟著帳戶改了，之前選的是這個。 */
  const [replacedCurrency, setReplacedCurrency] = useState('');
  const [customCurrency, setCustomCurrency] = useState(false);
  const [draft, setDraft] = useState<FormDraft | null>(null);

  const dateGiven = isCalendarIsoDate(initial?.date);
  const scanned = useRef(new Set<ScannedField>());
  const accountPicked = useRef(false);
  const transferPicked = useRef(false);
  const currencyPicked = useRef(false);
  const amountEdited = useRef(false);
  const started = useRef(false);
  if (!started.current) {
    started.current = true;
    const given = initial?.transaction;
    if (given || dateGiven) scanned.current.add('date');
    if (values.amount) scanned.current.add('amount');
    if (values.note) scanned.current.add('note');
    accountPicked.current = !!given;
  }

  const receipt = useReceipt({ transaction: edit ? initial?.transaction : undefined, setValues, touched: scanned, locked });
  const { discardScan } = receipt;
  const update = useCallback((patch: Partial<FormValues>) => setValues((now) => ({ ...now, ...patch })), [setValues]);
  const fail = useCallback((field: ErrorField, message: string) => setError({ field, message, id: Date.now() }), []);
  const clearError = useCallback((...fields: ErrorField[]) => {
    setError((now) => (now && (fields.length === 0 || fields.includes(now.field)) ? null : now));
  }, []);

  // ── 帳戶 ──
  const accountOf = (id: string) => data.accounts.find((account) => account.id === id) ?? null;
  const from = accountOf(values.fromAccountId);
  const to = accountOf(values.toAccountId);
  const transfer = values.type === 'transfer';
  const currency = transfer ? accountCurrency(from) : values.currency;

  // 帳戶讀到之後帶入預設值，使用者已經選過就不動。轉入帳戶不猜，一定要自己選，手快才不會轉錯。
  useEffect(() => {
    if (edit || status !== 'ready') return;
    setValues((now) => {
      const next = { ...now };
      const preferred = defaultAccount(data.accounts, data.defaultCurrency, habits?.account, now.type);
      // 以前的紀錄比較晚讀到，這時還沒選分類就換成最近用的帳戶。幣別會變的話不換，已經打的金額才不會變意思。
      const replaceable = !now.accountId || (!now.categoryId && accountCurrency(preferred) === now.currency);
      if (!accountPicked.current && replaceable && preferred) {
        next.accountId = preferred.id;
        if (!currencyPicked.current) next.currency = accountCurrency(preferred);
      }
      if (transferPicked.current) return next;
      if (!initial?.transaction) next.fromAccountId = preferred?.id ?? '';
      else if (!now.fromAccountId && now.toAccountId !== preferred?.id) next.fromAccountId = preferred?.id ?? '';
      return next;
    });
  }, [edit, status, data, habits, initial?.transaction, setValues]);

  // ── 金額 ──
  const result = useMemo(() => evaluateAmount(values.amount, currencyDecimals(currency)), [values.amount, currency]);
  // 編輯時沒有動過金額，就送出原本的數字，不經過整理。
  const original = edit && !amountEdited.current ? Number(initial?.transaction?.originalAmount ?? initial?.transaction?.amount) : NaN;
  const amount = original > 0 ? original : result.status === 'ok' ? Number(result.text) : 0;
  const exchange = useExchange({ values, setValues, amount, account: accountOf(values.accountId), active: status === 'ready', original: edit ? initial?.transaction : undefined });

  // ── 分類 ──
  const [openedAt] = useState(() => { const now = partsInTz(timezone); return now.hour * 60 + now.minute; });
  const arrangement = useMemo(
    () => (transfer ? null : arrangeCategories(habits, values.type as 'expense' | 'income', data.categories, openedAt)),
    [transfer, habits, values.type, data.categories, openedAt],
  );
  const choices = useMemo(() => selectableCategories(data.categories, values.type), [data.categories, values.type]);
  const suggestions = useSuggestions({ note: values.note, type: values.type, enabled: !edit });

  const setAmount = (typed: string) => {
    amountEdited.current = true;
    scanned.current.add('amount');
    clearError('amount', 'form');
    update({ amount: normalizeAmount(typed) });
  };

  const setType = (type: FormType) => {
    if (type === values.type) return;
    discardScan();
    clearError();
    update({ type, categoryId: '', uncategorized: false });
  };

  const pickCategory = (categoryId: string) => {
    clearError('category', 'form');
    setValues((now) => {
      const remembered = edit || accountPicked.current ? undefined : accountForCategory(data.accounts, habits?.uses[categoryId]?.account, now);
      return { ...now, categoryId, uncategorized: false, ...(remembered ? { accountId: remembered.id } : {}) };
    });
  };

  const skipCategory = () => { clearError('category', 'form'); update({ categoryId: '', uncategorized: true }); };

  const pickAccount = (accountId: string) => {
    if (accountId === values.accountId) return;
    discardScan();
    clearError('form');
    accountPicked.current = true;
    const next = accountCurrency(accountOf(accountId));
    // 換帳戶時幣別跟著改，已經打了金額或自己選過幣別的要講清楚。
    setReplacedCurrency(next !== values.currency && (currencyPicked.current || values.amount) ? values.currency : '');
    currencyPicked.current = false;
    // 換一張卡，手續費重新算。
    update({ accountId, currency: next, fxRate: '', fxRateEdited: false, ...(edit ? { fxFeeEdited: false } : {}) });
  };

  const pickCurrency = (code: string) => {
    if (code === values.currency) return;
    discardScan();
    clearError('currency', 'form');
    setReplacedCurrency('');
    currencyPicked.current = true;
    update({ currency: code, fxRate: '', fxRateEdited: false });
  };

  const setDate = (date: string) => { scanned.current.add('date'); clearError('date', 'form'); update({ date }); };
  const setNote = (note: string) => { scanned.current.add('note'); update({ note }); };
  const setTransferAccount = (side: 'from' | 'to', id: string) => {
    clearError('from', 'to', 'form');
    transferPicked.current = true;
    update(side === 'from' ? { fromAccountId: id } : { toAccountId: id });
  };
  const swap = () => { clearError('from', 'to', 'form'); transferPicked.current = true; update({ fromAccountId: values.toAccountId, toAccountId: values.fromAccountId }); };

  /** 還不能存的原因，照畫面由上到下。 */
  const check = (): { field: ErrorField; message: string } | null => {
    if (!(original > 0) && result.status !== 'ok') {
      const messages = { empty: 'needAmount', notPositive: 'notPositive', divideByZero: 'divideByZero', tooBig: 'tooBig' } as const;
      return { field: 'amount', message: t(`ui.add.${messages[result.status]}`) };
    }
    if (transfer) {
      if (!values.fromAccountId) return { field: 'from', message: t('ui.add.missingFrom') };
      if (!values.toAccountId) return { field: 'to', message: t('ui.add.missingTo') };
      if (values.fromAccountId === values.toAccountId) return { field: 'to', message: t('features.transactions.messages.transferSameAccount') };
    } else {
      if (!/^[A-Z]{3}$/.test(values.currency)) return { field: 'currency', message: t('features.accounts.messages.currencyInvalid') };
      if (!values.categoryId && !values.uncategorized && choices.length > 0) return { field: 'category', message: t('ui.add.needCategory') };
    }
    if (!isCalendarIsoDate(values.date)) return { field: 'date', message: t('features.transactions.messages.dateRequired') };
    return null;
  };

  // ── 沒存就關掉的內容 ──
  const hasContent = !!(values.amount || values.note.trim() || values.categoryId || values.tagIds.length || receipt.files.length);
  useEffect(() => {
    if (edit || !user || !activeId || initial?.transaction) return;
    setDraft(readTransactionDraft<FormDraft>(user.id, activeId));
  }, [edit, user, activeId, initial?.transaction]);

  const keepDraft = (attempt: FormDraft['attempt']) => {
    // 登出之後不能再寫回去。
    if (edit || !hasContent || !openedIn || !user || boundUserId() !== user.id) return;
    const savedAt = Date.now();
    draftPhotos = receipt.files.length ? { savedAt, files: receipt.files } : null;
    writeTransactionDraft(user.id, { ledgerId: openedIn, savedAt, values, attempt } as FormDraft);
  };
  const forgetDraft = () => {
    setDraft(null);
    draftPhotos = null;
    if (user) removeTransactionDraft(user.id);
  };
  /** 接續上次的內容。回傳上次的識別碼，之後再存才不會變成兩筆。 */
  const resumeDraft = () => {
    if (!draft) return null;
    discardScan();
    clearError();
    accountPicked.current = true;
    transferPicked.current = true;
    currencyPicked.current = true;
    amountEdited.current = true;
    scanned.current = new Set(['amount', 'date', 'note']);
    setValues(draft.values);
    if (draftPhotos?.savedAt === draft.savedAt) receipt.restore(draftPhotos.files);
    setDraft(null);
    return draft.attempt;
  };

  /** 連續記帳的下一筆：留下類型、日期、帳戶和幣別，其他清空。 */
  const startNext = () => {
    receipt.clear();
    clearError();
    setReplacedCurrency('');
    scanned.current = new Set(['date']);
    amountEdited.current = false;
    setValues((now) => ({
      ...now, amount: '', categoryId: '', uncategorized: false, note: '', tagIds: [], excludeFromStats: false, fxFee: '', fxFeeEdited: false,
    }));
  };

  return {
    mode, edit, editId: String(initial?.transaction?.id ?? ''), today, values, update, data, status, retry, settled, error, fail, clearError,
    result, amount, currency, transfer, from, to, exchange, receipt,
    arrangement, choices, shops, suggestions,
    setAmount, setType, pickCategory, skipCategory, pickAccount, pickCurrency, setDate, setNote, setTransferAccount, swap,
    customCurrency, setCustomCurrency, replacedCurrency, undoCurrency: () => pickCurrency(replacedCurrency),
    lock: (on: boolean) => { locked.current = on; },
    check, draft, hasContent, keepDraft, forgetDraft, resumeDraft, dismissDraft: () => setDraft(null), startNext,
    account: accountOf(values.accountId),
    category: data.categories.find((category) => category.id === values.categoryId) ?? null,
  };
}

export type TransactionFormModel = ReturnType<typeof useTransactionForm>;
