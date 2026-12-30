'use client';

import { usePathname } from 'next/navigation';
import { createContext, useCallback, useContext, useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { apiGet } from '@/lib/clientApi';
import { useActiveLedger } from '../LedgerSwitcher';
import { forgetJoined, recallJoined, useInviteMemory } from './memory';
import {
  isMissingApi, nextChange, NOTHING, putAway, readReceived, seeJoins, toExpand, unseenJoins,
  type JoinedLedger, type Received, type ReceivedInvite, type RecentJoin,
} from './model';

interface Invites {
  /** 還沒回覆的邀請，新的在前。 */
  list: readonly ReceivedInvite[];
  /** 寄到這個信箱、但還沒證明信箱是本人的份數。 */
  unverified: number;
  /** failed 是從來沒有讀到過。讀到過的話，之後連不上照樣用原本的。 */
  status: 'loading' | 'ready' | 'failed';
  reload: () => void;
  /** 首頁要展開的那一張。按過「晚點再說」的不展開。 */
  expanded: ReceivedInvite | 'unverified' | null;
  /** 按了「晚點再說」。shown 是正在看的那一張。 */
  later: (shown?: ReceivedInvite) => void;
  /** 上一次按「晚點再說」的時間，待處理的那一列用它亮一下。 */
  laterAt: number;
  /** 正在回覆的那一份。沒收到回應時，重讀後它可能已經不在清單裡（其實加入了），也要留著讓人再按一次。 */
  hold: (invite: ReceivedInvite | null) => void;
  /** 已經回覆，或不能用了：馬上從畫面拿掉，再重新讀取。 */
  drop: (id: string) => void;
  /** 有人加入我的帳本，這台裝置還沒看過的。 */
  joins: readonly RecentJoin[];
  sawJoins: () => void;
  /** 剛加入的那一本。離開首頁或換到別本就不再說明。 */
  joined: JoinedLedger | null;
  closeJoined: () => void;
}

const none = () => {};
const InvitesContext = createContext<Invites>({
  list: [], unverified: 0, status: 'loading', reload: none, expanded: null, later: none, laterAt: 0, hold: none, drop: none, joins: [], sawJoins: none, joined: null, closeJoined: none,
});

/** 別人寄給我的帳本邀請。首頁、鈴鐺和帳本頁讀同一份。 */
export const useInvites = () => useContext(InvitesContext);

const FRESH_MS = 60_000;

export function InvitesProvider({ children }: { children: ReactNode }) {
  const userId = useCurrentUser().user?.id ?? '';
  const [data, setData] = useState<Received | null>(null);
  const [failed, setFailed] = useState(false);
  const [held, hold] = useState<ReceivedInvite | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const [laterAt, setLaterAt] = useState(0);
  const [memory, remember] = useInviteMemory(userId);
  const request = useRef(0);
  const askedAt = useRef(0);

  const reload = useCallback(() => {
    const current = ++request.current;
    askedAt.current = Date.now();
    setFailed(false); // 再試一次時要看得到正在讀
    apiGet('/api/ledgers/invitations').then(readReceived, (error: unknown) => {
      if (isMissingApi(error)) return NOTHING; // 伺服器還沒更新，沒有這件事，不是讀不到
      throw error;
    }).then((next) => {
      if (current !== request.current) return;
      setData((old) => (JSON.stringify(old) === JSON.stringify(next) ? old : next));
      setNow(Date.now());
    }, () => { if (current === request.current) setFailed(true); });
  }, []);

  // 時機和帳本清單相同：剛打開、換頁或切回這個分頁時隔了一陣子、恢復連線。
  const refresh = useCallback(() => { if (Date.now() - askedAt.current > FRESH_MS) reload(); }, [reload]);
  const pathname = usePathname();
  useEffect(() => {
    // 首頁和帳本頁馬上要用；其他頁只有鈴鐺，和待處理一樣，讓頁面自己的請求先送出。
    if (pathname === '/dashboard' || pathname === '/settings/ledgers') { refresh(); return; }
    const timer = window.setTimeout(refresh, 300);
    return () => window.clearTimeout(timer);
  }, [pathname, refresh]);
  useEffect(() => {
    const onVisible = () => { if (document.visibilityState === 'visible') refresh(); };
    document.addEventListener('visibilitychange', onVisible);
    window.addEventListener('online', reload);
    return () => {
      document.removeEventListener('visibilitychange', onVisible);
      window.removeEventListener('online', reload);
      request.current += 1;
      askedAt.current = 0;
    };
  }, [refresh, reload]);

  // 進入最後一天、到期的那一刻，畫面要跟著變。
  const change = data ? nextChange(data.invitations, now) : Infinity;
  useEffect(() => {
    if (change === Infinity) return;
    const timer = window.setTimeout(() => { setNow(Date.now()); reload(); }, Math.max(0, change - Date.now()) + 1000);
    return () => window.clearTimeout(timer);
  }, [change, reload]);

  const drop = useCallback((id: string) => {
    hold((old) => (old?.id === id ? null : old));
    setData((old) => old && { ...old, invitations: old.invitations.filter((invite) => invite.id !== id) });
    reload();
  }, [reload]);

  const [joined, setJoined] = useState<JoinedLedger | null>(null);
  useLayoutEffect(() => setJoined(recallJoined()), []);
  const closeJoined = useCallback(() => { forgetJoined(); setJoined(null); }, []);
  const { activeId } = useActiveLedger();
  const elsewhere = pathname !== '/dashboard' || (activeId !== '' && activeId !== joined?.ledgerId);
  useEffect(() => { if (joined && elsewhere) closeJoined(); }, [closeJoined, elsewhere, joined]);

  const value = useMemo<Invites>(() => {
    const received = data ?? NOTHING, { invitations, unverified } = received;
    return {
      list: held && !invitations.some(({ id }) => id === held.id) ? [held, ...invitations] : invitations,
      unverified, status: data ? 'ready' : failed ? 'failed' : 'loading', reload,
      // 還不知道是誰以前，不知道哪些收起來過。
      expanded: userId ? held ?? toExpand(received, memory, now) : null,
      later: (shown) => { remember(putAway(received, memory, Date.now(), shown)); setLaterAt(Date.now()); hold(null); },
      laterAt, hold, drop,
      joins: userId ? unseenJoins(received, memory) : [],
      sawJoins: () => remember(seeJoins(received, memory)),
      joined, closeJoined,
    };
  }, [closeJoined, data, drop, failed, held, joined, laterAt, memory, now, reload, remember, userId]);
  return <InvitesContext.Provider value={value}>{children}</InvitesContext.Provider>;
}
