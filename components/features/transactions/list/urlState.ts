'use client';

import { useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { filtersFromUrl, filtersToUrl, normalizeFilters, writeFilters, type Filters } from './filters';

/** 我們放在瀏覽紀錄裡的東西：清單讀到第幾筆、捲到哪裡，返回時才能停在原位。 */
type OwnState = { txCount?: number; txScroll?: number; txPanel?: boolean; uiSheet?: string };
const own = (): OwnState => {
  const { txCount, txScroll, txPanel, uiSheet } = (window.history.state ?? {}) as OwnState;
  return { txCount, txScroll, txPanel, uiSheet };
};

/**
 * 改網址的參數，不重新載入。Next.js 會接手這兩個函式，useSearchParams 會跟著更新。
 * push 才會多一筆瀏覽紀錄。
 */
export function changeUrl(edit: (params: URLSearchParams) => void, state: OwnState, push = false) {
  const params = new URLSearchParams(window.location.search);
  edit(params);
  const query = params.toString();
  window.history[push ? 'pushState' : 'replaceState'](state, '', window.location.pathname + (query ? `?${query}` : ''));
}

export const savedList = () => ({ count: own().txCount ?? 0, scroll: own().txScroll ?? 0 });
/** 只改紀錄裡的狀態，網址不變，也不必通知 Next.js。 */
export function saveList(state: Pick<OwnState, 'txCount' | 'txScroll'>) {
  window.history.replaceState({ ...window.history.state, ...state }, '');
}

/** today 是帳本時區的今天。沒有任何條件時看這個月，換日或換帳本時會跟著變。 */
export function useFilters(today: string, onChange: () => void) {
  const params = useSearchParams();
  const query = params.toString();
  const filters = useMemo(() => filtersFromUrl(new URLSearchParams(query), today), [query, today]);
  // 內容相同就用同一個物件，只有「打開哪一筆」改變時清單不必重讀。
  const key = writeFilters(filters).toString();
  const stable = useRef({ key, filters });
  if (stable.current.key !== key) stable.current = { key, filters };
  const current = stable.current.filters;
  const changed = useRef(onChange);
  useEffect(() => { changed.current = onChange; });

  const setFilters = useCallback((patch: Partial<Filters>) => {
    const next = normalizeFilters({ ...filtersFromUrl(new URLSearchParams(window.location.search), today), ...patch });
    // 打字時每個字都記一筆，返回鍵會按不完；在面板裡改時，那一筆已經是新的了。
    const typing = Object.keys(patch).every((name) => name === 'keyword');
    changed.current();
    changeUrl((search) => { filtersToUrl(next, today, search); search.delete('tx'); }, {}, !typing && !own().uiSheet);
  }, [today]);
  return { filters: current, filterKey: key, setFilters };
}

function useMedia(media: string) {
  const subscribe = useCallback((listener: () => void) => {
    const query = window.matchMedia(media);
    query.addEventListener('change', listener);
    return () => query.removeEventListener('change', listener);
  }, [media]);
  return useSyncExternalStore(subscribe, () => window.matchMedia(media).matches, () => false);
}
/** 電腦版（1200 以上）用表格與右側面板，其他寬度用卡片與滑出的面板。 */
export const useIsDesktop = () => useMedia('(min-width: 75em)');
export const useIsPhone = () => useMedia('not (min-width: 37.5em)');

const openInUrl = () => new URLSearchParams(window.location.search).get('tx');
const setTx = (id: string | null) => (params: URLSearchParams) => { if (id) params.set('tx', id); else params.delete('tx'); };

/**
 * 打開的是哪一筆，記在網址的 tx。
 * 電腦：打開時多一筆紀錄，換下一筆時取代它，按返回就關閉。
 * 手機：<Sheet> 自己會多一筆紀錄，等它放好之後把 tx 寫在那一筆上，返回時就會一起消失。
 */
export function useOpenTransaction(desktop: boolean) {
  const params = useSearchParams();
  const [openId, setOpenId] = useState(() => params.get('tx'));

  const open = useCallback((id: string) => {
    if (desktop) {
      const { txPanel, ...state } = own();
      const already = Boolean(openInUrl());
      changeUrl(setTx(id), { ...state, txPanel: already ? txPanel : true }, !already);
    }
    setOpenId(id);
  }, [desktop]);

  const close = useCallback(() => {
    setOpenId(null);
    if (!desktop) return; // 手機由 <Sheet> 收回那一筆紀錄
    if (own().txPanel) window.history.back();
    else changeUrl(setTx(null), own());
  }, [desktop]);

  /** 換了篩選條件，網址已經由 setFilters 處理，只要關掉畫面。 */
  const forget = useCallback(() => setOpenId(null), []);

  const isOpen = openId !== null;
  useEffect(() => {
    if (desktop || !openId) return;
    const { uiSheet, txPanel, ...state } = own();
    // 直接開啟帶有 tx 的網址：先把底下這一筆還原成清單，再讓面板疊上去。
    if (openInUrl()) changeUrl(setTx(null), state);
    // 面板也是稍後才放那一筆，要等它放好，否則 tx 會寫到底下的清單。
    let timer: ReturnType<typeof setTimeout>;
    const write = (tries: number) => {
      if (own().uiSheet) changeUrl(setTx(openId), own());
      else if (tries > 0) timer = setTimeout(() => write(tries - 1), 16);
    };
    timer = setTimeout(() => write(20));
    return () => clearTimeout(timer);
  }, [desktop, isOpen]); // eslint-disable-line react-hooks/exhaustive-deps -- 手機的面板不會在打開時換成別筆

  const opened = useRef(openId);
  useEffect(() => { opened.current = openId; });
  useEffect(() => {
    const onPopState = () => {
      const id = openInUrl();
      if (desktop || !id) setOpenId(id);
      // 手機按「下一頁」回到面板那一筆：面板已經關了，把網址改回清單。
      else if (!opened.current) changeUrl(setTx(null), { ...own(), uiSheet: undefined });
    };
    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, [desktop]);

  return { openId, open, close, forget };
}
