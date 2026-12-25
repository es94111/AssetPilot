'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { getActiveLedgerId } from '@/lib/clientApi';
import { todayInUserTz } from '@/lib/userTime';
import { ledgerApi } from './ledgerApi';
import type { Dividend, Trade } from './model';
import type { FeeSettings } from './tradeMath';
import type { RecordSave } from './useRecordSave';

export interface FormAccount { id: string; name: string; currency?: string; category?: string; account_type?: string; accountType?: string }

/** 表單需要的資料。帳本在打開的那一刻固定，讀和寫都只對那一本。 */
export function useFormContext(stockId: string | undefined) {
  const { timezone } = useActiveLedger();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [accounts, setAccounts] = useState<FormAccount[] | null>(null);
  const [settings, setSettings] = useState<FeeSettings | null>(null);
  const [records, setRecords] = useState<{ stockId: string; trades: Trade[]; dividends: Dividend[] } | null>(null);
  const [accountsFailed, setAccountsFailed] = useState(false);
  /** 哪一檔股票的紀錄讀不到。 */
  const [recordsFailed, setRecordsFailed] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let active = true;
    setAccountsFailed(false);
    api.get('/api/accounts').then((reply) => {
      const rows = Array.isArray(reply) ? reply : reply?.accounts;
      if (!Array.isArray(rows)) throw new Error('unexpected response');
      if (active) setAccounts(rows);
    }).catch(() => { if (active) setAccountsFailed(true); });
    api.get('/api/stock-settings').then((reply) => { if (active && Number.isFinite(reply?.feeRate)) setSettings(reply); }).catch(() => {
      // 讀不到費率時只是不能先估，伺服器存的時候仍然會算。
    });
    return () => { active = false; };
  }, [api, attempt]);

  useEffect(() => {
    if (!stockId) return;
    let active = true;
    setRecordsFailed(null);
    const query = `?stockId=${encodeURIComponent(stockId)}`;
    Promise.all([api.list<Trade>(`/api/stock-transactions${query}`), api.list<Dividend>(`/api/stock-dividends${query}`)]).then(
      ([trades, dividends]) => { if (active) setRecords({ stockId, trades, dividends }); },
      () => { if (active) setRecordsFailed(stockId); },
    );
    return () => { active = false; };
  }, [api, stockId, attempt]);

  const retry = useCallback(() => setAttempt((value) => value + 1), []);
  const current = records && records.stockId === stockId ? records : null;
  const failed = (accounts === null && accountsFailed) || (Boolean(stockId) && current === null && recordsFailed === stockId);
  /** 帳戶和這檔股票的紀錄都讀到了。還沒有就不能存，不然會存成沒有帳戶，或把當沖取消。 */
  const ready = accounts !== null && (!stockId || current !== null);
  return useMemo(() => ({
    api, accounts, settings, records: current, failed, ready, retry, today: todayInUserTz(timezone),
  }), [api, accounts, settings, current, failed, ready, retry, timezone]);
}
export type FormContext = ReturnType<typeof useFormContext>;

/**
 * 存檔前先問資料齊了沒。不齊就不送，在按鈕旁說原因，並且再讀一次；讀到後那段話自己消失。
 * 回傳 true 才可以送出。
 */
export function useReadyToSave({ ready, failed, retry }: FormContext, { fail }: Pick<RecordSave, 'fail'>) {
  const { t } = useT();
  const [asked, setAsked] = useState(false);
  const say = useRef(fail);
  say.current = fail;
  useEffect(() => {
    if (!asked) return;
    say.current(ready ? '' : t(failed ? 'ui.invest.form.contextFailed' : 'ui.invest.form.waitRecords'));
    if (ready) setAsked(false);
  }, [asked, ready, failed, t]);
  return () => {
    if (ready) return true;
    setAsked(true);
    if (failed) retry();
    return false;
  };
}

export const isSecurities = (account: FormAccount | undefined) =>
  account?.category === 'securities' || (account?.account_type ?? account?.accountType) === '證券帳戶';

/** 預設的帳戶：這檔股票上次用的，沒有的話用唯一的一個證券帳戶。都沒有就不猜。 */
export function usualAccount(accounts: readonly FormAccount[], used: readonly (string | null | undefined)[]): string {
  const last = used.find((id) => id && accounts.some((account) => account.id === id));
  if (last) return last;
  const brokers = accounts.filter(isSecurities);
  return brokers.length === 1 && !used.length ? brokers[0].id : '';
}
export const accountOptions = (accounts: readonly FormAccount[]) =>
  accounts.map((account) => ({ value: account.id, label: account.currency && account.currency !== 'TWD' ? `${account.name}（${account.currency}）` : account.name }));
