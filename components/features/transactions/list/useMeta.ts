'use client';

import { useEffect, useMemo } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { useReferenceData } from '@/hooks/useReferenceData';
import { loadReference, referenceKey } from '@/lib/referenceData';
import type { Meta } from './model';

const FIRST_RETRY = 2000;
const LAST_RETRY = 60_000;

/** 帳戶、分類、標籤的名稱。讀不到時清單照常顯示，只是少了名稱，隔一陣子再試，間隔越來越久。 */
export function useMeta(): Meta | null {
  const { user } = useCurrentUser();
  const { activeId } = useActiveLedger();
  const key = referenceKey(user?.id, activeId);
  const data = useReferenceData(key);
  useEffect(() => {
    if (!key) return;
    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    const load = async (wait = FIRST_RETRY) => {
      clearTimeout(timer);
      const complete = await loadReference(key).then((next) => next.tags !== null, () => false);
      if (active && !complete) timer = setTimeout(() => load(Math.min(LAST_RETRY, wait * 2)), wait);
    };
    const onOnline = () => void load();
    void load();
    window.addEventListener('online', onOnline);
    return () => { active = false; clearTimeout(timer); window.removeEventListener('online', onOnline); };
  }, [key]);
  return useMemo(() => (data?.tags ? { accounts: data.accounts, categories: data.categories, tags: data.tags } : null), [data]);
}
