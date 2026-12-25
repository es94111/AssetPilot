'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { ledgerApi } from '@/lib/saveOnce';
import { RecurringFxRequestGuard, type FxRateRequestToken } from '@/lib/recurringFxRequest';

const rateOf = (reply: any, currency: string) => {
  const found = Array.isArray(reply?.rates) ? reply.rates.find((rate: any) => rate.currency === currency) : null;
  return Number(found?.rateToTwd) > 0 ? String(found.rateToTwd) : '';
};

/**
 * 換成別的外幣時自動讀匯率。kept 是原本就有匯率的幣別（編輯中的、建議帶來的），不會自己換掉。
 * 慢的舊回應、自己填過的匯率，都由 RecurringFxRequestGuard 擋下。
 */
export function useRate({ api, currency, kept, onRate }: { api: ReturnType<typeof ledgerApi>; currency: string; kept: string | null; onRate: (currency: string, rate: string) => void }) {
  const [status, setStatus] = useState<'' | 'loading' | 'failed'>('');
  const guard = useRef(new RecurringFxRequestGuard()), edited = useRef(false), now = useRef(currency), apply = useRef(onRate);
  now.current = currency;
  apply.current = onRate;

  const read = useCallback(async (request: FxRateRequestToken) => {
    setStatus('loading');
    let rate = '';
    try {
      rate = rateOf(await api.send('POST', '/api/exchange-rates/refresh', { currencies: [request.currency] }), request.currency);
    } catch { /* 改用上次存下來的匯率。 */ }
    if (!rate) rate = await api.get('/api/exchange-rates').then((reply) => rateOf(reply, request.currency), () => '');
    if (!guard.current.isLatest(request)) return;
    setStatus(rate ? '' : 'failed');
    if (rate && guard.current.canApply(request, { currentCurrency: now.current, preservedHistoricalCurrency: null, fxRateManuallyEdited: edited.current })) apply.current(request.currency, rate);
  }, [api]);

  useEffect(() => {
    const requests = guard.current;
    setStatus('');
    edited.current = false;
    if (currency !== 'TWD' && currency !== kept) void read(requests.begin(currency));
    return () => requests.invalidate();
  }, [currency, kept, read]);

  return {
    status,
    /** 自己填了匯率，還沒回來的就不要了。 */
    typed: useCallback(() => { edited.current = true; guard.current.invalidate(); setStatus(''); }, []),
    /** 換成現在的匯率。 */
    refresh: useCallback(() => { edited.current = false; void read(guard.current.begin(now.current)); }, [read]),
  };
}
