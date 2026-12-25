'use client';

import { useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useRef, useState } from 'react';
import { changeUrl } from '../transactions/list/urlState';

type OwnState = { acctPanel?: boolean; uiSheet?: string };
const own = (): OwnState => {
  const { acctPanel, uiSheet } = (window.history.state ?? {}) as OwnState;
  return { acctPanel, uiSheet };
};
const inUrl = () => new URLSearchParams(window.location.search).get('account');
const setAccount = (id: string | null) => (params: URLSearchParams) => { if (id) params.set('account', id); else params.delete('account'); };

/**
 * 打開的是哪個帳戶，記在網址的 account，可以分享、返回、重新整理。做法和交易頁的明細相同：
 * 電腦打開時多一筆瀏覽紀錄，換帳戶時取代它；手機由 <Sheet> 多放一筆，等它放好再把 account 寫上去。
 */
export function useOpenAccount(desktop: boolean) {
  const params = useSearchParams();
  const [openId, setOpenId] = useState(() => params.get('account'));

  const open = useCallback((id: string) => {
    if (desktop) {
      const { acctPanel, ...state } = own();
      const already = Boolean(inUrl());
      changeUrl(setAccount(id), { ...state, acctPanel: already ? acctPanel : true } as OwnState, !already);
    }
    setOpenId(id);
  }, [desktop]);

  const close = useCallback(() => {
    setOpenId(null);
    if (!desktop) return; // 手機由 <Sheet> 收回那一筆紀錄
    if (own().acctPanel) window.history.back();
    else changeUrl(setAccount(null), own());
  }, [desktop]);

  const isOpen = openId !== null;
  useEffect(() => {
    if (desktop || !openId) return;
    const { uiSheet, acctPanel, ...state } = own();
    // 直接開啟帶有 account 的網址：先把底下這一筆還原成清單，再讓面板疊上去。
    if (inUrl()) changeUrl(setAccount(null), state);
    let timer: ReturnType<typeof setTimeout>;
    const writeUrl = (tries: number) => {
      if (own().uiSheet) changeUrl(setAccount(openId), own());
      else if (tries > 0) timer = setTimeout(() => writeUrl(tries - 1), 16);
    };
    timer = setTimeout(() => writeUrl(20));
    return () => clearTimeout(timer);
  }, [desktop, isOpen]); // eslint-disable-line react-hooks/exhaustive-deps -- 手機的面板不會在打開時換成別的帳戶

  const opened = useRef(openId);
  useEffect(() => { opened.current = openId; });
  useEffect(() => {
    const onPopState = () => {
      const id = inUrl();
      if (desktop || !id) setOpenId(id);
      // 手機按「下一頁」回到面板那一筆：面板已經關了，把網址改回清單。
      else if (!opened.current) changeUrl(setAccount(null), { ...own(), uiSheet: undefined });
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, [desktop]);

  return { openId, open, close };
}
