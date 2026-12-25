'use client';

import { useSyncExternalStore } from 'react';
import { todayInUserTz } from '@/lib/userTime';

/** 帳本時區的今天。頁面開著過了半夜也會換。還沒接手畫面時是空字串。 */
export function useToday(timezone: string) {
  return useSyncExternalStore((listener) => {
    const timer = setInterval(listener, 60_000);
    document.addEventListener('visibilitychange', listener);
    return () => { clearInterval(timer); document.removeEventListener('visibilitychange', listener); };
  }, () => todayInUserTz(timezone), () => '');
}
