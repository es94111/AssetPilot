'use client';

import { usePathname } from 'next/navigation';
import { useEffect, useRef, useState } from 'react';

let count = 0;

/**
 * 面板打開時多放一筆瀏覽紀錄，手機按「返回」會先關面板，不會離開頁面。
 * 從別的方式關閉時，把那一筆收回。換到別的頁面時自動關閉。
 *
 * 面板裡要換頁就直接換，不要先關再換：收回紀錄和換頁同時發生，換頁會被取消。
 */
export function useBackToClose(open: boolean, onClose: () => void) {
  const close = useRef(onClose);
  useEffect(() => {
    close.current = onClose;
  });

  const pathname = usePathname();
  const openedOn = useRef(pathname);
  useEffect(() => {
    if (openedOn.current !== pathname && open) close.current();
    openedOn.current = pathname;
  }, [pathname, open]);

  useEffect(() => {
    if (!open) return;
    const id = `sheet-${++count}`;
    let added = false;
    // 等一下再放：開發模式會把 effect 跑兩次，直接放會多一筆。
    const timer = setTimeout(() => {
      history.pushState({ ...history.state, uiSheet: id }, '');
      added = true;
    });
    const onPopState = (event: PopStateEvent) => {
      // 還停在自己這一筆，代表關掉的是疊在上面的另一個面板。
      if (!added || event.state?.uiSheet === id) return;
      added = false;
      close.current();
    };
    window.addEventListener('popstate', onPopState);
    return () => {
      clearTimeout(timer);
      window.removeEventListener('popstate', onPopState);
      if (added && history.state?.uiSheet === id) history.back();
    };
  }, [open]);
}

/**
 * 還不能關的面板，例如只顯示一次的復原碼：按返回時留在原地，由 onBack 說明原因，不會離開頁面。
 * onBack 決定可以關時，自己把 open 改成 false。
 */
export function useBackToAsk(open: boolean, onBack: () => void) {
  const [resting, setResting] = useState(false);
  useBackToClose(open && !resting, () => {
    onBack();
    setResting(true); // 剛才那一筆紀錄用掉了，歇一下再放一筆，下一次按返回才攔得住
  });
  useEffect(() => {
    if (resting) setResting(false);
  }, [resting]);
}
