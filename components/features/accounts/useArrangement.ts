'use client';

import { useCallback, useEffect, useState } from 'react';
import { DEFAULT_ARRANGEMENT, type Arrangement } from './model';

const keyOf = (ledgerId: string) => `assetpilot.accounts-order:${ledgerId}`;

function read(ledgerId: string): Arrangement {
  try {
    const saved = JSON.parse(window.localStorage.getItem(keyOf(ledgerId)) ?? 'null');
    if (!saved || !['manual', 'balance', 'name'].includes(saved.sort)) return DEFAULT_ARRANGEMENT;
    return { sort: saved.sort, ids: Array.isArray(saved.ids) ? saved.ids.filter((id: unknown) => typeof id === 'string') : [] };
  } catch {
    return DEFAULT_ARRANGEMENT;
  }
}

/** 帳戶怎麼排，每本帳本分開記，存在這台裝置。瀏覽器不給存時，這次開啟期間仍然有效。 */
export function useArrangement(ledgerId: string) {
  const [arrangement, setArrangement] = useState<Arrangement>(DEFAULT_ARRANGEMENT);
  useEffect(() => {
    if (!ledgerId) return;
    setArrangement(read(ledgerId));
    const onStorage = (event: StorageEvent) => { if (event.key === null || event.key === keyOf(ledgerId)) setArrangement(read(ledgerId)); };
    window.addEventListener('storage', onStorage);
    return () => window.removeEventListener('storage', onStorage);
  }, [ledgerId]);
  const save = useCallback((next: Arrangement) => {
    setArrangement(next);
    try { window.localStorage.setItem(keyOf(ledgerId), JSON.stringify(next)); } catch { /* 只在這次有效 */ }
  }, [ledgerId]);
  return [arrangement, save] as const;
}
