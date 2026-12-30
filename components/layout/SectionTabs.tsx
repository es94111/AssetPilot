'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useLayoutEffect, useRef } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { play } from '@/lib/motion';
import { sectionOf, tabOf, type NavSection } from './navigation';
import { movesByHand } from './routeMotion';
import { useIsAdmin } from './useIsAdmin';

/** 上一次的底線在畫面上的位置。分頁列跟著每一頁重新畫，要記在外面才知道從哪裡滑過來。 */
let line: { section: string; path: string; left: number; width: number } | null = null;

/** 頁內分頁。每一個都是連結，手機可以橫滑，目前的分頁會自動捲進畫面。 */
export default function SectionTabs() {
  const pathname = usePathname();
  const section = sectionOf(pathname);
  if (!section || section.tabs.length === 0) return null;
  return <Tabs section={section} pathname={pathname} />;
}

function Tabs({ section, pathname }: { section: NavSection; pathname: string }) {
  const { t } = useT();
  const list = useRef<HTMLElement>(null);
  const admin = useIsAdmin(section.tabs.some(item => item.admin));
  const active = tabOf(section, pathname);
  const tabs = section.tabs.filter(item => !item.admin || admin || item === active);

  useLayoutEffect(() => {
    const node = list.current;
    if (!node) return;
    // 只捲分頁列自己。scrollIntoView 會連頁面一起捲，返回上一頁時就回不到原位。
    const current = node.querySelector<HTMLElement>('[aria-current]');
    if (current) node.scrollLeft = current.offsetLeft - (node.clientWidth - current.offsetWidth) / 2;
    // 外框補的那一份分頁平常是藏起來的，不算。
    if (current && active && node.offsetParent) {
      const from = line, box = current.getBoundingClientRect();
      const width = Number.parseFloat(getComputedStyle(current, '::after').width) || box.width;
      line = { section: section.id, path: active.path, left: box.left, width };
      if (from?.section === section.id && from.path !== active.path && movesByHand()) {
        play(current, [{ transform: `translateX(${from.left - box.left}px) scaleX(${from.width / width})` }, { transform: 'none' }], { id: 'shell-tab', pseudoElement: '::after' });
      }
    }
    const mark = () => {
      node.toggleAttribute('data-before', node.scrollLeft > 4);
      node.toggleAttribute('data-after', node.scrollLeft < node.scrollWidth - node.clientWidth - 4);
    };
    mark();
    node.addEventListener('scroll', mark, { passive: true });
    const observer = new ResizeObserver(mark);
    observer.observe(node);
    return () => {
      node.removeEventListener('scroll', mark);
      observer.disconnect();
    };
  }, [pathname, tabs.length]); // eslint-disable-line react-hooks/exhaustive-deps -- 只看換到哪一頁

  return (
    <nav ref={list} className="section-tabs" aria-label={t('ui.shell.tabs.label', { name: t(section.label) })}>
      {tabs.map(item => (
        <Link
          key={item.path}
          href={item.path}
          data-focus-key={`tab:${item.path}`}
          aria-current={pathname === item.path ? 'page' : item === active ? 'location' : undefined}
        >
          {t(item.label)}
        </Link>
      ))}
    </nav>
  );
}
