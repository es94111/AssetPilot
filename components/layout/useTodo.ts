'use client';

import { usePathname } from 'next/navigation';
import { useCallback, useEffect, useState, useSyncExternalStore } from 'react';
import { useInvites } from '@/components/features/ledgers/invites/InvitesProvider';
import type { ReceivedInvite } from '@/components/features/ledgers/invites/model';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { apiGet, DATA_CHANGED_EVENT } from '@/lib/clientApi';
import { getQueueSummary, OFFLINE_QUEUE_EVENT } from '@/lib/clientOfflineQueue';
import type { HomeData } from '@/types/api';
import { useCurrentUser } from './CurrentUserProvider';

type Remote = { invoices: number; recurring: number; shortfall: string | null; partial: boolean };
export type Todo = Remote & {
  waiting: number; failed: number; total: number; loading: boolean;
  /** 別人寄給我的帳本邀請。和目前選哪一本帳無關，只能看的人也有。 */
  invites: readonly ReceivedInvite[];
  /** 寄到這個信箱、但還沒證明信箱是本人的份數。 */
  unverified: number;
};

const FRESH_MS = 5 * 60_000;
// 換頁時五分鐘內沿用，不必每頁重新查詢。首頁讀到的也會放進來。
let cache: { key: string; at: number; value: Remote } | null = null;
let pending: { key: string; promise: Promise<Remote> } | null = null;

const fromHome = (todo: HomeData['todo']): Remote => ({ invoices: todo.invoices, recurring: todo.recurring, shortfall: todo.shortfall?.date ?? null, partial: false });

const load = (): Promise<Remote> => (apiGet('/api/home') as Promise<HomeData>).then(({ todo }) => fromHome(todo))
  .catch(() => ({ invoices: 0, recurring: 0, shortfall: null, partial: true }));

const watchers = new Set<() => void>();
const keyOf = (userId: string, ledgerId: string) => `${userId}|${ledgerId}`;
/** 首頁剛讀到的內容裡就有待處理的事，直接拿來用，不必為了鈴鐺再問一次。 */
export function rememberTodo(userId: string, ledgerId: string, todo: HomeData['todo']) {
  cache = { key: keyOf(userId, ledgerId), at: Date.now(), value: fromHome(todo) };
  watchers.forEach(notify => notify());
}

function watchQueue(listener: () => void) {
  window.addEventListener(OFFLINE_QUEUE_EVENT, listener);
  window.addEventListener('storage', listener);
  return () => {
    window.removeEventListener(OFFLINE_QUEUE_EVENT, listener);
    window.removeEventListener('storage', listener);
  };
}

/** 待處理的事。`open` 是清單正打開：這時馬上查，平常等頁面忙完再查。 */
export function useTodo(open: boolean): Todo & { reload: () => void } {
  const userId = useCurrentUser().user?.id ?? '';
  const { activeId, ledgers, readOnly } = useActiveLedger();
  const { list: invites, unverified, status, reload: reloadInvites } = useInvites();
  const key = userId && activeId && ledgers.length > 0 ? keyOf(userId, activeId) : '';
  // 首頁自己會讀，讀到時用 rememberTodo 送過來。
  const pathname = usePathname();
  const onHome = pathname === '/dashboard';
  const [, refresh] = useState(0);

  // 字串才能比較前後有沒有變。
  const queue = useSyncExternalStore(watchQueue, () => {
    const { pending: waiting, failed } = getQueueSummary();
    return `${waiting}|${failed}`;
  }, () => '0|0');
  const [waiting, failed] = queue.split('|').map(Number);

  const run = useCallback((force: boolean) => {
    if (!key) return;
    if (!force && cache?.key === key && Date.now() - cache.at < FRESH_MS) return;
    if (pending?.key !== key || force) pending = { key, promise: load() };
    const mine = pending;
    mine.promise.then(value => {
      if (pending === mine) {
        cache = { key, at: Date.now(), value };
        pending = null;
      }
      refresh(count => count + 1);
    });
  }, [key]);

  useEffect(() => {
    const notify = () => refresh(count => count + 1);
    watchers.add(notify);
    return () => { watchers.delete(notify); };
  }, []);

  useEffect(() => {
    if (!key) return;
    if (open) {
      run(cache?.value.partial === true);
      return;
    }
    if (onHome) return;
    // 讓頁面自己的請求先送出。
    const timer = window.setTimeout(() => run(false), 300);
    return () => window.clearTimeout(timer);
  }, [key, open, onHome, pathname, run]);

  useEffect(() => {
    let timer = 0;
    const onChange = () => {
      if (cache) cache = { ...cache, at: 0 };
      pending = null; // 還在路上的那一次是改之前的，回來也不能用
      window.clearTimeout(timer);
      if (!onHome) timer = window.setTimeout(() => run(false), 1500);
    };
    window.addEventListener(DATA_CHANGED_EVENT, onChange);
    return () => {
      window.clearTimeout(timer);
      window.removeEventListener(DATA_CHANGED_EVENT, onChange);
    };
  }, [onHome, run]);

  const remote = key && cache?.key === key ? cache.value : null;
  const value: Remote = { ...(remote ?? { invoices: 0, recurring: 0, shortfall: null, partial: false }), ...(readOnly && { invoices: 0, recurring: 0 }) }; // 檢視者改不了發票和固定收支，不叫他去處理
  return {
    ...value, waiting, failed, invites, unverified,
    partial: value.partial || status === 'failed',
    total: waiting + failed + value.invoices + value.recurring + (value.shortfall ? 1 : 0) + invites.length + unverified,
    loading: !remote || status === 'loading',
    reload: () => { run(true); if (status === 'failed') reloadInvites(); },
  };
}
