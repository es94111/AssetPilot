'use client';

import { useEffect, useRef, type ReactNode } from 'react';
import { useHideAmounts } from '@/lib/displayPreferences';
import { glow } from '@/lib/motion';
import { cn } from '@/lib/utils';

/**
 * 包住會跟著記帳變動的重要數字：數值變了就直接換成新的，底色亮一下再淡掉。
 * 不滾動、不跑過中間的值：那些都是假的金額，截圖或瞄一眼就會看錯，報讀軟體也會念出來。
 * 隱藏金額時不亮，否則看得出剛才有變動。
 */
export function Live({ value, of, children, className }: {
  value: number | null | undefined;
  /** 目前看的是哪一份，例如月份或篩選條件。換成別份時不亮。 */
  of: string;
  children: ReactNode;
  className?: string;
}) {
  const [hidden] = useHideAmounts();
  const box = useRef<HTMLSpanElement>(null);
  const shown = hidden || value === null || value === undefined ? null : value;
  const seen = useRef({ value: shown, of });
  useEffect(() => {
    const before = seen.current;
    seen.current = { value: shown, of };
    if (before.of === of && before.value !== null && shown !== null && before.value !== shown && box.current) glow(box.current, '0.25em');
    if (shown === null) for (const animation of box.current?.getAnimations() ?? []) animation.cancel();
  }, [shown, of]);
  return <span ref={box} className={cn('ui-live', className)}>{children}</span>;
}
