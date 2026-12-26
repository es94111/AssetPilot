import { useEffect, useState } from 'react';
import { apiGet, apiPost } from '@/lib/clientApi';

const rateOf = (reply: any, currency: string) => String(reply?.rates?.find((one: any) => one.currency === currency)?.rateToTwd ?? '');

/** 外幣換台幣的匯率。先用帳本存的，沒有再去抓；都沒有就留空請人填。自己填過的不會被蓋掉。 */
export function useRate(currency: string): [string, (value: string) => void] {
  const [typed, setTyped] = useState<Record<string, string>>({});
  const [found, setFound] = useState<Record<string, string>>({});
  useEffect(() => {
    if (!currency || currency === 'TWD') return;
    let active = true;
    void (async () => {
      let rate = rateOf(await apiGet('/api/exchange-rates').catch(() => null), currency);
      rate ||= rateOf(await apiPost('/api/exchange-rates/refresh', { currencies: [currency] }).catch(() => null), currency);
      if (active && rate) setFound((before) => ({ ...before, [currency]: rate }));
    })();
    return () => { active = false; };
  }, [currency]);
  return [typed[currency] ?? found[currency] ?? '', (value) => setTyped((before) => ({ ...before, [currency]: value }))];
}
