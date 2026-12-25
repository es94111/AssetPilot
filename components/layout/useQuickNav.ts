'use client';

import { useCallback, useMemo, useSyncExternalStore } from 'react';
import { lastVerifiedUserId } from '@/lib/clientOfflineQueue';
import {
  DEFAULT_QUICK_NAV, legacyNavStorageKey, normalizeQuickNav, parseQuickNav, quickNavStorageKey, type QuickNavId, type QuickNavSlots,
} from '@/lib/navigationPreferences';
import { useCurrentUser } from './CurrentUserProvider';

const listeners = new Set<() => void>();
/** 瀏覽器不給存時，這次開啟期間仍然有效。 */
const unsaved = new Map<string, string>();

function subscribe(listener: () => void) {
  listeners.add(listener);
  window.addEventListener('storage', listener);
  return () => {
    listeners.delete(listener);
    window.removeEventListener('storage', listener);
  };
}

function read(userId: string): string {
  const key = quickNavStorageKey(userId);
  try {
    return JSON.stringify(parseQuickNav(unsaved.get(key) ?? window.localStorage.getItem(key), window.localStorage.getItem(legacyNavStorageKey(userId))));
  } catch {
    return JSON.stringify(parseQuickNav(unsaved.get(key) ?? null));
  }
}

const initial = JSON.stringify(DEFAULT_QUICK_NAV);

/** 手機底部中間兩格。每台裝置、每個使用者各自記住。 */
export function useQuickNav(): { slots: QuickNavSlots; save: (slots: readonly QuickNavId[]) => void; canSave: boolean } {
  const userId = useCurrentUser().user?.id;
  // 身分還在確認時先用上次的使用者，才不會先閃過預設項目。
  const raw = useSyncExternalStore(subscribe, () => read(userId ?? lastVerifiedUserId()), () => initial);
  const slots = useMemo(() => normalizeQuickNav(JSON.parse(raw)), [raw]);

  const save = useCallback((next: readonly QuickNavId[]) => {
    if (!userId) return;
    const key = quickNavStorageKey(userId);
    const value = JSON.stringify(normalizeQuickNav([...next]));
    try {
      window.localStorage.setItem(key, value);
    } catch {
      unsaved.set(key, value);
    }
    listeners.forEach(listener => listener());
  }, [userId]);

  return { slots, save, canSave: !!userId };
}
