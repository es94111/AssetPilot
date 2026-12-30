'use client';

import { createContext, useContext, useLayoutEffect, useMemo, useState, type AnimationEvent, type ReactNode } from 'react';

const Leaving = createContext<{ staying: boolean; gone: () => void } | null>(null);

/**
 * 「有才顯示」的面板與對話框包在這裡，關閉時會先播完離場動畫再拿掉。
 * 裡面照樣寫 `<Sheet open …>`，不必多記一個開關：
 *
 *   <Presence>{openId && <DetailPanel id={openId} … />}</Presence>
 */
export function Presence({ children }: { children: ReactNode }) {
  const here = Boolean(children);
  const [kept, setKept] = useState(children);
  if (here && kept !== children) setKept(children);
  const value = useMemo(() => ({ staying: here, gone: () => setKept(null) }), [here]);
  return kept || here ? <Leaving value={value}>{here ? children : kept}</Leaving> : null;
}

/**
 * <Sheet> 與 <Dialog> 用。一放進畫面就是打開的，要先畫一次關著的樣子，進場動畫才會播；
 * 外面的 <Presence> 要拿掉它時先關起來，播完再通知。
 */
export function usePresence(open: boolean | undefined) {
  const leaving = useContext(Leaving);
  const [drawn, setDrawn] = useState(false);
  useLayoutEffect(() => setDrawn(true), []);
  return {
    open: Boolean(open) && drawn && leaving?.staying !== false,
    onOpenChangeComplete: (now: boolean) => { if (!now && leaving?.staying === false) leaving.gone(); },
  };
}

/** 不是用 <Sheet> 做的面板，例如電腦版停在右邊的明細。回傳的屬性放在最外層。 */
export function useLeaving() {
  const leaving = useContext(Leaving);
  if (leaving?.staying !== false) return {};
  // 裡面的動畫結束時也會往上傳，只聽自己的。
  const done = (event: AnimationEvent) => { if (event.target === event.currentTarget) leaving.gone(); };
  return { inert: true, 'data-closing': '', onAnimationEnd: done, onAnimationCancel: done };
}
