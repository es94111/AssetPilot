'use client';

import { useEffect, useRef, useState } from 'react';
import { todayInUserTz } from '@/lib/userTime';

/** 帳本時區的今天。過了半夜或回到這個分頁時自己換，onNewDay 讓頁面重讀（結帳日、這一期會跟著變）。 */
export function useLedgerToday(timezone: string, onNewDay: () => void) {
  const [today, setToday] = useState(() => (timezone ? todayInUserTz(timezone) : ''));
  const changed = useRef(onNewDay);
  useEffect(() => { changed.current = onNewDay; });
  const last = useRef(today);
  useEffect(() => {
    if (!timezone) return;
    const check = () => {
      const now = todayInUserTz(timezone);
      if (now === last.current) return;
      if (last.current) changed.current();
      last.current = now;
      setToday(now);
    };
    check();
    const timer = window.setInterval(check, 30_000);
    document.addEventListener('visibilitychange', check);
    return () => { window.clearInterval(timer); document.removeEventListener('visibilitychange', check); };
  }, [timezone]);
  return today;
}
