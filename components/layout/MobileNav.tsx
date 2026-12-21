'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { activeMainSection, getMainNavItems, MORE_NAV_ITEM } from './navigation';
import { useT } from '@/components/i18n/I18nProvider';
import { useMainNavigation } from './useMainNavigation';

export default function MobileNav({ userId }: { userId: string }) {
  const pathname = usePathname();
  const { t } = useT();
  const { ids } = useMainNavigation(userId);
  const activeSection = activeMainSection(pathname, ids);
  const navItems = [...getMainNavItems(ids), MORE_NAV_ITEM];

  return (
    <nav
      aria-label={t('shell.mainNav')}
      className="app-mobile-nav fixed inset-x-0 bottom-0 z-30 grid border-t px-2 pb-[env(safe-area-inset-bottom)] backdrop-blur-md lg:hidden"
      style={{
        gridTemplateColumns: `repeat(${navItems.length}, minmax(0, 1fr))`,
        background: 'var(--surface-glass)',
        borderColor: 'var(--glass-border)',
      }}
    >
      {navItems.map(({ id, path, label, icon: Icon }) => {
        const active = activeSection === id;
        return (
          <Link
            key={path}
            href={path}
            aria-current={pathname === path ? 'page' : active ? 'location' : undefined}
            className={`flex min-h-16 min-w-0 flex-col items-center justify-center gap-1 rounded-2xl px-0.5 py-2 text-[10.5px] font-semibold transition-colors duration-150 active:scale-95 focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-primary ${
              active
                ? 'text-[var(--primary-solid)] dark:text-[var(--primary)]'
                : 'text-[var(--text-muted)]'
            }`}
          >
            <span
              className={`flex h-8 w-12 items-center justify-center rounded-full border transition-colors duration-150 ${
                active
                  ? 'border-[var(--border)] bg-[var(--primary-light-bg)] shadow-xs scale-105'
                  : 'border-transparent bg-transparent'
              }`}
            >
              <Icon size={20} aria-hidden="true" />
            </span>
            <span className="max-w-full break-words text-center leading-tight">{t(label)}</span>
          </Link>
        );
      })}
    </nav>
  );
}
