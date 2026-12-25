'use client';

import { useEffect, useState } from 'react';
import { apiGet } from '@/lib/clientApi';

// 沿用上次的結果，「管理後台」才不會每次都晚一步跳出來，也不必每一頁都問。登入的人改變時一定會整頁重新載入。
let known = false;
let readAt = 0;
const FRESH_MS = 60_000;

/** 只決定要不要顯示管理後台的入口。`needed` 是 false 時不查詢。 */
export function useIsAdmin(needed = true): boolean {
  const [admin, setAdmin] = useState(known);
  useEffect(() => {
    if (!needed || Date.now() - readAt < FRESH_MS) return;
    let live = true;
    apiGet('/api/auth/me').then((data: { user?: { isAdmin?: boolean } }) => {
      known = data.user?.isAdmin === true;
      readAt = Date.now();
      if (live) setAdmin(known);
    }).catch(() => {}); // 讀不到就不顯示入口，頁面自己會說明權限
    return () => { live = false; };
  }, [needed]);
  return needed && admin;
}
