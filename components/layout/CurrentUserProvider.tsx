'use client';

import { usePathname } from 'next/navigation';
import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from 'react';
import { apiGet } from '@/lib/clientApi';
import { OFFLINE_QUEUE_AUTH_SIGNAL } from '@/lib/clientOfflineQueue';
import { isValidIanaTimezone } from '@/lib/userTime';

export interface CurrentUser {
  id: string;
  email: string;
  timezone: string;
  isAdmin: boolean;
}

type CurrentUserState = { user: CurrentUser | null; error: unknown };
type CurrentUserValue = CurrentUserState & { retry: () => void };

const CurrentUserContext = createContext<CurrentUserValue>({ user: null, error: null, retry: () => {} });

/** 目前登入者。`user` 與 `error` 都是 null 時代表還在確認身分。 */
export function useCurrentUser() {
  return useContext(CurrentUserContext);
}

async function readUser(): Promise<CurrentUser> {
  const me = await apiGet('/api/users/me') as { id?: unknown; email?: unknown; timezone?: unknown; is_admin?: unknown };
  const id = String(me?.id || '');
  if (!id) throw new Error('使用者資料缺少 id');
  const timezone = String(me.timezone || '');
  return { id, email: String(me.email || ''), isAdmin: me.is_admin === true, timezone: isValidIanaTimezone(timezone) ? timezone : 'Asia/Taipei' };
}

/**
 * 每次換頁都向伺服器確認登入者：共用 Cookie 的其他分頁可能已經換人登入，拿舊的身分
 * 去同步會把前一個人的離線資料送到現在的帳號。確認時畫面照常使用，發現換了人就整頁重新載入。
 */
export function CurrentUserProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<CurrentUserState>({ user: null, error: null });
  const request = useRef(0);
  const verified = useRef('');

  const load = useCallback(() => {
    const current = ++request.current;
    setState({ user: null, error: null });
    readUser().then((user) => {
      if (current !== request.current) return;
      verified.current = user.id;
      setState({ user, error: null });
    }).catch((error: unknown) => {
      if (current === request.current) setState({ user: null, error });
    });
  }, []);

  useEffect(() => {
    load();
    const reloadUnverified = () => { if (!verified.current) load(); };
    // 確認途中其他分頁登出或換人，這次的回應可能是舊身分，要重新確認。
    const onStorage = (event: StorageEvent) => {
      if (event.key === OFFLINE_QUEUE_AUTH_SIGNAL) reloadUnverified();
    };
    // 瀏覽器按上一頁可能直接還原凍結的舊畫面，登出後就會看到前一位的資料。
    const onPageShow = (event: PageTransitionEvent) => {
      if (event.persisted) window.location.reload();
    };
    window.addEventListener('online', reloadUnverified);
    window.addEventListener('storage', onStorage);
    window.addEventListener('pageshow', onPageShow);
    return () => {
      request.current += 1;
      window.removeEventListener('online', reloadUnverified);
      window.removeEventListener('storage', onStorage);
      window.removeEventListener('pageshow', onPageShow);
    };
  }, [load]);

  const pathname = usePathname();
  useEffect(() => {
    if (!verified.current) return; // 剛打開，上面已經在確認
    let live = true;
    readUser().then((user) => {
      if (!live) return;
      if (user.id !== verified.current) window.location.reload();
      else setState((old) => (old.user?.timezone === user.timezone && old.user.isAdmin === user.isAdmin ? old : { user, error: null }));
    }).catch(() => {}); // 登入過期會自己轉去登入頁；連不上時沿用剛才確認過的
    return () => { live = false; };
  }, [pathname]);

  return <CurrentUserContext.Provider value={{ ...state, retry: load }}>{children}</CurrentUserContext.Provider>;
}
