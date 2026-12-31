'use client';

import { createContext, useContext, useLayoutEffect, useMemo, useState, type AnimationEvent, type ComponentPropsWithRef, type KeyboardEvent, type ReactNode, type SyntheticEvent } from 'react';

const Leaving = createContext<{ staying: boolean; gone: () => void } | null>(null);

/**
 * 「有才顯示」的面板與對話框包在這裡，關閉時會先播完離場動畫再拿掉。
 * 裡面照樣寫 `<Sheet open …>`，不必多記一個開關：
 *
 *   <Presence>{asking && <DeleteDialog item={asking} … />}</Presence>
 *
 * 和不包的時候一樣，每次打開都是新的一份。關到一半又打開時，不會留著上次打的字或「送出中」的樣子。
 * 點另一列會在原地換內容的明細給 swap，關到一半又打開就直接拉回來。
 */
export function Presence({ children, swap = false }: { children: ReactNode; swap?: boolean }) {
  const outer = useContext(Leaving);
  const here = Boolean(children);
  const [kept, setKept] = useState(children);
  const [round, setRound] = useState({ here, count: 0 });
  if (here && kept !== children) setKept(children);
  if (round.here !== here) setRound({ here, count: round.count + (here && !swap ? 1 : 0) });
  // 外面那一層在關時，裡面還開著的也一起收，例如刪掉帳戶時的明細和確認視窗。
  const staying = here && outer?.staying !== false;
  const value = useMemo(() => ({ staying, gone: () => { if (!here) setKept(null); } }), [here, staying]);
  return kept || here ? <Leaving key={round.count} value={value}>{here ? children : kept}</Leaving> : null;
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

const swallow = (event: SyntheticEvent) => { event.preventDefault(); event.stopPropagation(); };
const CLOSING = {
  onClickCapture: swallow, onSubmitCapture: swallow,
  onKeyDownCapture: (event: KeyboardEvent) => { if (event.key === 'Enter' || event.key === ' ') swallow(event); },
};
/**
 * <Sheet> 與 <Dialog> 的最外層。關閉以後還看得到 150 毫秒，這段時間按到什麼都不算：
 * 取消刪除後馬上又碰到「刪除」，不能真的刪掉。不用 inert，那一下會落到下面那一層的按鈕上。
 */
export const popupBox = (props: ComponentPropsWithRef<'div'>, { open }: { open: boolean }) => <div {...props} {...(open ? null : CLOSING)} />;

/** 不是用 <Sheet> 做的面板，例如電腦版停在右邊的明細。回傳的屬性放在最外層。 */
export function useLeaving() {
  const leaving = useContext(Leaving);
  if (leaving?.staying !== false) return {};
  // 裡面的動畫結束時也會往上傳，只聽自己的。
  const done = (event: AnimationEvent) => { if (event.target === event.currentTarget) leaving.gone(); };
  return { inert: true, 'data-closing': '', onAnimationEnd: done, onAnimationCancel: done };
}
