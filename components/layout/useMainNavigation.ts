'use client';

import { useCallback, useEffect, useState } from 'react';
import {
  DEFAULT_PRIMARY_NAV_IDS,
  normalizePrimaryNavIds,
  parsePrimaryNavIds,
  primaryNavigationStorageKey,
  type PrimaryNavId,
} from '@/lib/navigationPreferences';
import { lastVerifiedUserId } from '@/lib/clientOfflineQueue';
import { useCurrentUser } from './CurrentUserProvider';

const UPDATE_EVENT = 'assetpilot:primary-navigation-updated';

export function useMainNavigation() {
  const userId = useCurrentUser().user?.id;
  const [ids, setIds] = useState<PrimaryNavId[]>([...DEFAULT_PRIMARY_NAV_IDS]);

  useEffect(() => {
    const load = () => {
      try {
        // 身分還在確認時先用上次的使用者，避免每次換頁導覽列都先閃過預設項目。
        const storageKey = primaryNavigationStorageKey(userId ?? lastVerifiedUserId());
        setIds(parsePrimaryNavIds(window.localStorage.getItem(storageKey)));
      } catch {
        setIds([...DEFAULT_PRIMARY_NAV_IDS]);
      }
    };
    load();
    window.addEventListener('storage', load);
    window.addEventListener(UPDATE_EVENT, load);
    return () => {
      window.removeEventListener('storage', load);
      window.removeEventListener(UPDATE_EVENT, load);
    };
  }, [userId]);

  const save = useCallback((value: unknown) => {
    if (!userId) return;
    const next = normalizePrimaryNavIds(value);
    setIds(next);
    try {
      window.localStorage.setItem(primaryNavigationStorageKey(userId), JSON.stringify(next));
      window.dispatchEvent(new Event(UPDATE_EVENT));
    } catch {
      // Keep the choice for this page even if browser storage is unavailable.
    }
  }, [userId]);

  return { ids, save, canSave: !!userId };
}
