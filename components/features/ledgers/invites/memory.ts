'use client';

import { useCallback, useMemo, useSyncExternalStore } from 'react';
import { readMemory, type InviteMemory, type JoinedLedger } from './model';

const keyOf = (userId: string) => `assetpilot:invites:${userId}`;
/** 瀏覽器不給存時，這次開啟期間仍然有效。 */
const kept = new Map<string, string>();
const watchers = new Set<() => void>();

function watch(notify: () => void) {
  watchers.add(notify);
  window.addEventListener('storage', notify); // 別的分頁按了「晚點再說」
  return () => {
    watchers.delete(notify);
    window.removeEventListener('storage', notify);
  };
}
function recall(key: string) {
  try { return localStorage.getItem(key) ?? kept.get(key) ?? null; } catch { return kept.get(key) ?? null; }
}

/** 收起來的邀請、看過的消息，只記在這台裝置，每個人分開記。 */
export function useInviteMemory(userId: string): [InviteMemory, (next: InviteMemory) => void] {
  const text = useSyncExternalStore(watch, () => (userId ? recall(keyOf(userId)) : null), () => null);
  const remember = useCallback((next: InviteMemory) => {
    if (!userId) return;
    kept.set(keyOf(userId), JSON.stringify(next));
    try { localStorage.setItem(keyOf(userId), JSON.stringify(next)); } catch { /* 上面那一份還在 */ }
    watchers.forEach((notify) => notify());
  }, [userId]);
  return [useMemo(() => readMemory(text), [text]), remember];
}

const JOINED = 'assetpilot:joined-ledger';

/** 加入之後會重新載入網頁，先記下是哪一本，打開它的首頁時才說明得出來。只留在這個分頁。 */
export function rememberJoined({ ledgerId, ledgerName, role }: JoinedLedger) {
  try { sessionStorage.setItem(JOINED, JSON.stringify({ ledgerId, ledgerName, role })); } catch { /* 不能存就不說明 */ }
}
export function recallJoined(): JoinedLedger | null {
  try {
    const { ledgerId = '', ledgerName = '', role = '' } = JSON.parse(sessionStorage.getItem(JOINED) ?? '{}') ?? {};
    return ledgerId ? { ledgerId: String(ledgerId), ledgerName: String(ledgerName), role: String(role) } : null;
  } catch {
    return null;
  }
}
export function forgetJoined() {
  try { sessionStorage.removeItem(JOINED); } catch { /* 本來就沒有存 */ }
}
