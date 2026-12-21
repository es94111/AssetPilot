'use client';

import { useCallback, useEffect, useState } from 'react';
import {
  DEFAULT_PRIMARY_NAV_IDS,
  normalizePrimaryNavIds,
  parsePrimaryNavIds,
  primaryNavigationStorageKey,
  type PrimaryNavId,
} from '@/lib/navigationPreferences';

const UPDATE_EVENT = 'assetpilot:primary-navigation-updated';

export function useMainNavigation(userId: string) {
  const storageKey = primaryNavigationStorageKey(userId);
  const [ids, setIds] = useState<PrimaryNavId[]>([...DEFAULT_PRIMARY_NAV_IDS]);

  useEffect(() => {
    const load = () => {
      try {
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
  }, [storageKey]);

  const save = useCallback((value: unknown) => {
    const next = normalizePrimaryNavIds(value);
    setIds(next);
    try {
      window.localStorage.setItem(storageKey, JSON.stringify(next));
      window.dispatchEvent(new Event(UPDATE_EVENT));
    } catch {
      // Keep the choice for this page even if browser storage is unavailable.
    }
  }, [storageKey]);

  return { ids, save };
}
