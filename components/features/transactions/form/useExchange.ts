import { useCallback, useEffect, useState, type Dispatch, type SetStateAction } from 'react';
import { ApiResponseError, apiGet, apiPost } from '@/lib/clientApi';
import { accountCurrency, type FormAccount, type FormValues } from './types';

const rateOf = (reply: any, currency: string): string => {
  const matched = Array.isArray(reply?.rates) ? reply.rates.find((rate: any) => rate.currency === currency) : null;
  return matched?.rateToTwd ? String(matched.rateToTwd) : '';
};

type Fee = number | 'loading' | 'failed';

/**
 * 編輯外幣支出時，原本記的手續費。它在帳上是另一筆，清單沒有帶過來。
 * 不先讀出來的話，只改備註也會把自己填過的手續費換成自動算的。
 */
function useStoredFee(row: any): [Fee, () => void] {
  const needed = !!row && row.type === 'expense' && accountCurrency(row) !== 'TWD' && !(Number(row.fxFee) > 0) && !!row.linkedId;
  const [fee, setFee] = useState<Fee>(() => (needed ? 'loading' : Math.round(Number(row?.fxFee) || 0)));
  const [attempt, setAttempt] = useState(0);
  const id = needed ? String(row.linkedId) : '';
  useEffect(() => {
    if (!id) return;
    let active = true;
    setFee('loading');
    apiGet(`/api/transactions/${id}`)
      .then((linked) => { if (active) setFee(linked?.isFxFee ? Math.round(Number(linked.amount) || 0) : 0); })
      .catch((error) => { if (active) setFee(error instanceof ApiResponseError && error.status === 404 ? 0 : 'failed'); });
    return () => { active = false; };
  }, [id, attempt]);
  return [fee, useCallback(() => setAttempt((count) => count + 1), [])];
}

/** 外幣的匯率與海外刷卡手續費。使用者改過的數字不會被自動帶入的蓋掉。 */
export function useExchange({ values, setValues, amount, account, active, original }: {
  values: FormValues;
  setValues: Dispatch<SetStateAction<FormValues>>;
  /** 算好的金額，還不能存時是 0。 */
  amount: number;
  account: FormAccount | null;
  active: boolean;
  /** 編輯中的交易。 */
  original?: any;
}) {
  const edit = !!original;
  const [loading, setLoading] = useState(false);
  const { currency, type } = values;
  const foreign = type !== 'transfer' && currency !== 'TWD';

  const fetchRate = useCallback(async (code: string) => {
    if (!/^[A-Z]{3}$/.test(code)) return;
    const fill = (rate: string) => {
      if (rate) setValues((now) => (now.currency === code && !now.fxRateEdited ? { ...now, fxRate: rate } : now));
    };
    setLoading(true);
    try {
      fill(rateOf(await apiPost('/api/exchange-rates/refresh', { currencies: [code] }), code));
    } catch {
      try {
        fill(rateOf(await apiGet('/api/exchange-rates'), code));
      } catch {
        // 讀不到時仍然可以自己填，或由伺服器用系統匯率。
      }
    } finally {
      setLoading(false);
    }
  }, [setValues]);

  // 編輯既有的交易時不自動換匯率，否則只改備註也會改到台幣金額。
  useEffect(() => {
    if (active && !edit && foreign) void fetchRate(currency);
  }, [active, edit, foreign, currency, fetchRate]);

  // 海外刷卡手續費只適用外幣的信用卡支出。
  const feeRate = account?.category === 'credit_card' ? Number(account.overseasFeeRate) || 0 : 0;
  const [storedFee, retryFee] = useStoredFee(original);
  const wasForeign = edit && original.type === 'expense' && accountCurrency(original) !== 'TWD';
  // 卡片後來不收手續費了，之前記好的那一筆仍然留著。
  const keepsFee = wasForeign && Number(storedFee) > 0 && account?.id === (original.accountId ?? original.account_id) && currency === accountCurrency(original);
  const feeApplies = type === 'expense' && foreign && (feeRate > 0 || keepsFee);
  const rate = Number(values.fxRate);
  const autoFee = feeApplies && amount > 0 && rate > 0 ? Math.max(0, Math.round(amount * rate * feeRate / 100)) : 0;

  // 編輯時先放原本的手續費。和自動算的一樣才讓它跟著金額變，不一樣就是自己填過的。
  const [feeReady, setFeeReady] = useState(!wasForeign);
  useEffect(() => {
    if (feeReady || !active || typeof storedFee !== 'number') return;
    setFeeReady(true);
    if (!feeApplies || storedFee === autoFee) return;
    setValues((now) => ({ ...now, fxFee: String(storedFee), fxFeeEdited: true }));
  }, [feeReady, active, storedFee, feeApplies, autoFee, setValues]);

  useEffect(() => {
    if (!active || !feeReady) return;
    const next = feeApplies ? (autoFee > 0 ? String(autoFee) : '') : '';
    setValues((now) => ((feeApplies && now.fxFeeEdited) || now.fxFee === next ? now : { ...now, fxFee: next, fxFeeEdited: false }));
  }, [active, feeReady, feeApplies, autoFee, setValues]);

  return {
    foreign, loading: loading && foreign, feeRate, feeApplies, autoFee,
    /** 還不知道原本的手續費，這時存檔會改掉它。 */
    feeUnknown: !feeReady && type === 'expense' && foreign, feeFailed: storedFee === 'failed', retryFee,
    /** 打開時帳上的手續費，還沒讀到時是 0。 */
    storedFee: typeof storedFee === 'number' ? storedFee : 0,
    feeTouched: values.fxFeeEdited && Number(values.fxFee) !== storedFee,
    /** 約當台幣，不含手續費。還不知道匯率時是 null。 */
    twd: foreign && amount > 0 && rate > 0 ? Math.round(amount * rate) : null,
  };
}
