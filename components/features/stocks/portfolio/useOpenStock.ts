'use client';

import { useCallback, useEffect, useState } from 'react';

/** 寬到清單和個股可以並排。 */
export const DESKTOP = '(min-width: 75em)';
const read = () => (typeof window === 'undefined' ? null : new URLSearchParams(window.location.search).get('stock'));
function write(id: string | null) {
  const params = new URLSearchParams(window.location.search);
  if (id) params.set('stock', id); else params.delete('stock');
  const query = params.toString();
  // 那一筆紀錄上的其他內容要留著。少了 Next 的標記，按返回或關掉面板時它會把整頁重新載入。
  window.history.replaceState(window.history.state ?? {}, '', window.location.pathname + (query ? `?${query}` : ''));
}

/**
 * 正在看哪一檔，記在網址的 stock。
 * 電腦：清單一直都在，換一檔只取代網址，按返回會直接離開這一頁。
 * 手機與平板：<Sheet> 自己會多一筆瀏覽紀錄，等它放好之後把 stock 寫在那一筆上，返回時一起消失。
 */
export function useOpenStock(desktop: boolean) {
  const [openId, setOpenId] = useState(read);
  const open = useCallback((id: string | null) => {
    setOpenId(id);
    if (desktop) write(id);
  }, [desktop]);

  const isOpen = openId !== null;
  useEffect(() => {
    // 剛接手的那一瞬間 desktop 一律是 false，要直接問瀏覽器，電腦的網址才不會被清掉。
    if (desktop || !openId || window.matchMedia(DESKTOP).matches) return;
    if (read()) write(null); // 直接打開帶有 stock 的網址：底下那一筆先還原成清單
    let timer: ReturnType<typeof setTimeout>;
    const later = (tries: number) => {
      if ((window.history.state as { uiSheet?: string } | null)?.uiSheet) write(openId);
      else if (tries > 0) timer = setTimeout(() => later(tries - 1), 16);
    };
    timer = setTimeout(() => later(20));
    return () => clearTimeout(timer);
  }, [desktop, isOpen]); // eslint-disable-line react-hooks/exhaustive-deps -- 面板打開時不會換成別檔

  return { openId, open };
}
