'use client';

import { useEffect, useState } from 'react';

/** 每次隔幾秒再讀。伺服器查漲跌大約兩秒一檔，全部加起來夠查五十檔。 */
const WAITS = [3, 4, 6, 8, 10, 15, 15, 15, 20, 20, 20];

/**
 * 伺服器還在背景查股價時，隔幾秒重讀一次，查好了就停。回傳是不是還在等，等太久就不再等。
 * pending 是回應裡的 dayChangePending 或 pricesPending，at 每讀到一份回應就不同，例如讀到的時間。
 */
export function usePendingReload(pending: boolean, at: unknown, reload: () => void): boolean {
  const [tries, setTries] = useState(0);
  if (!pending && tries > 0) setTries(0);
  const waiting = pending && tries < WAITS.length;

  useEffect(() => {
    if (!waiting) return;
    const again = () => { setTries((count) => count + 1); reload(); };
    const timer = setTimeout(() => {
      if (document.visibilityState === 'visible') again();
      else document.addEventListener('visibilitychange', again, { once: true });
    }, WAITS[tries] * 1000);
    return () => { clearTimeout(timer); document.removeEventListener('visibilitychange', again); };
  }, [waiting, tries, at, reload]);

  return waiting;
}
