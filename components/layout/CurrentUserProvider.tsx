'use client';

import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from 'react';
import { apiGet } from '@/lib/clientApi';
import { OFFLINE_QUEUE_AUTH_SIGNAL } from '@/lib/clientOfflineQueue';
import { isValidIanaTimezone } from '@/lib/userTime';

export interface CurrentUser {
  id: string;
  timezone: string;
}

type CurrentUserState = { user: CurrentUser | null; error: unknown };
type CurrentUserValue = CurrentUserState & { retry: () => void };

const CurrentUserContext = createContext<CurrentUserValue>({ user: null, error: null, retry: () => {} });

/** 目前登入者。`user` 與 `error` 都是 null 時代表還在確認身分。 */
export function useCurrentUser() {
  return useContext(CurrentUserContext);
}

/**
 * 每次進入頁面都向伺服器確認登入者，不沿用前一頁的結果：共用 Cookie 的其他分頁
 * 可能已經換人登入，拿舊的身分去同步會把前一個人的離線資料送到現在的帳號。
 */
export function CurrentUserProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<CurrentUserState>({ user: null, error: null });
  const request = useRef(0);
  const verified = useRef(false);

  const load = useCallback(() => {
    const current = ++request.current;
    setState({ user: null, error: null });
    apiGet('/api/users/me').then((me: { id?: unknown; timezone?: unknown }) => {
      if (current !== request.current) return;
      const id = String(me?.id || '');
      if (!id) throw new Error('使用者資料缺少 id');
      const timezone = String(me.timezone || '');
      verified.current = true;
      setState({ user: { id, timezone: isValidIanaTimezone(timezone) ? timezone : 'Asia/Taipei' }, error: null });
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

  return <CurrentUserContext.Provider value={{ ...state, retry: load }}>{children}</CurrentUserContext.Provider>;
}
