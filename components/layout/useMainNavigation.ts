'use client';

import { useCallback, useEffect, useState } from 'react';
import {
  DEFAULT_PRIMARY_NAV_IDS,
  normalizePrimaryNavIds,
  parsePrimaryNavIds,
  type PrimaryNavId,
} from '@/lib/navigationPreferences';

const STORAGE_KEY = 'assetpilot.primary-navigation.v1';
const UPDATE_EVENT = 'assetpilot:primary-navigation-updated';

export function useMainNavigation() {
  const [ids, setIds] = useState<PrimaryNavId[]>([...DEFAULT_PRIMARY_NAV_IDS]);

  useEffect(() => {
    const load = () => {
      try {
        setIds(parsePrimaryNavIds(window.localStorage.getItem(STORAGE_KEY)));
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
  }, []);

  const save = useCallback((value: unknown) => {
    const next = normalizePrimaryNavIds(value);
    setIds(next);
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(next));
      window.dispatchEvent(new Event(UPDATE_EVENT));
    } catch {
      // Keep the choice for this page even if browser storage is unavailable.
    }
  }, []);

  return { ids, save };
}
