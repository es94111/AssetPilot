'use client';

import { useCurrentUser } from './CurrentUserProvider';

/** 入口跟著換頁時確認的登入身分更新。後台頁面和每支管理 API 仍會另外檢查權限。 */
export function useIsAdmin(needed = true): boolean {
  const { user } = useCurrentUser();
  return needed && user?.isAdmin === true;
}
