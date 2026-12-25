'use client';

import Link from 'next/link';
import { useEffect, useRef, type ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface TabsProps<T extends string> {
  /** 這排分頁的名稱，會被報讀。 */
  label: string;
  /** 目前這一頁，由網址算出來，不要另外存狀態。 */
  current: T;
  items: readonly { id: T; label: ReactNode; href: string }[];
  className?: string;
}

/** 同一層的幾個頁面。每個分頁都是網址，可以分享、按上一頁。只是換資料的算法時用 <Segmented>。 */
export function Tabs<T extends string>({ label, current, items, className }: TabsProps<T>) {
  const list = useRef<HTMLElement>(null);
  // 分頁多到要橫向捲動時，讓目前這一頁看得到。
  useEffect(() => {
    const nav = list.current;
    const active = nav?.querySelector<HTMLElement>('[aria-current="page"]');
    if (!nav || !active) return;
    const start = active.offsetLeft - nav.offsetLeft;
    if (start < nav.scrollLeft || start + active.offsetWidth > nav.scrollLeft + nav.clientWidth) {
      nav.scrollLeft = start - 16;
    }
  }, [current]);
  return (
    <nav
      ref={list}
      aria-label={label}
      className={cn('flex gap-6 overflow-x-auto border-b border-line [scrollbar-width:none]', className)}
    >
      {items.map(({ id, label: text, href }) => (
        <Link
          key={id}
          href={href}
          aria-current={id === current ? 'page' : undefined}
          className="type-body relative flex min-h-12 min-w-11 shrink-0 items-center justify-center font-medium whitespace-nowrap text-text2 hover:text-text focus-visible:-outline-offset-2 aria-[current=page]:font-bold aria-[current=page]:text-text aria-[current=page]:after:absolute aria-[current=page]:after:inset-x-0 aria-[current=page]:after:bottom-0 aria-[current=page]:after:h-[3px] aria-[current=page]:after:rounded-t-[3px] aria-[current=page]:after:bg-accent forced-colors:aria-[current=page]:after:bg-[Highlight]"
        >
          {text}
        </Link>
      ))}
    </nav>
  );
}
