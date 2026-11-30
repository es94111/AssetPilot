'use client';

import Link from 'next/link';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { useEffect, useState } from 'react';
import {
  KawaiiBellIcon,
  KawaiiMoonCloudIcon,
  KawaiiPilotMascot,
  KawaiiSparkleIcon,
  KawaiiSunCloudIcon,
} from '@/components/icons/KawaiiIcons';
import { useT } from '@/components/i18n/I18nProvider';
import { TRANSACTIONS_PATH, transactionsQuickAddHref } from '@/lib/transactionsQuickAdd';
import LedgerSwitcher, { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useTheme } from '@/hooks/useTheme';

export default function TopNav() {
  const router = useRouter();
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const { canWrite } = useActiveLedger();
  const { t } = useT();
  const { setTheme } = useTheme();
  const [isDark, setIsDark] = useState(false);

  useEffect(() => {
    const root = document.documentElement;
    const sync = () => setIsDark(root.classList.contains('dark-mode'));
    sync();
    const observer = new MutationObserver(sync);
    observer.observe(root, { attributes: true, attributeFilter: ['class'] });
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (
        !canWrite || event.defaultPrevented || event.repeat || event.isComposing
        || !event.altKey || event.ctrlKey || event.metaKey || event.shiftKey
        || (event.code !== 'KeyN' && event.key.toLowerCase() !== 'n')
        || target?.isContentEditable || target?.closest('input, textarea, select, [role="dialog"], dialog')
        || document.querySelector('[role="dialog"][data-state="open"], dialog[open]')
        || searchParams.has('action', 'add')
      ) return;
      event.preventDefault();
      router.push(transactionsQuickAddHref(pathname === TRANSACTIONS_PATH ? searchParams.toString() : ''));
    };
    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [canWrite, pathname, router, searchParams]);

  const themeToggleLabel = isDark ? t('shell.theme.light') : t('shell.theme.dark');
  const notificationsActive = pathname === '/settings/notifications';

  return (
    <header
      className="sticky top-0 z-20 flex min-h-14 items-center justify-between gap-2 border-b border-[var(--border)] px-3 py-1.5 backdrop-blur-md [padding-top:max(0.375rem,env(safe-area-inset-top))] lg:px-8"
      style={{ background: 'var(--surface-glass)' }}
    >
      <div className="flex min-w-0 flex-1 items-center gap-2 lg:hidden">
        {pathname === '/settings/ledgers' ? (
          <Link
            href="/dashboard"
            className="inline-flex items-center gap-2 rounded-2xl px-1.5 py-1 text-sm font-extrabold text-[var(--text)]"
          >
            <KawaiiPilotMascot size={26} aria-hidden="true" />
            <span>AssetPilot</span>
          </Link>
        ) : (
          <LedgerSwitcher inline />
        )}
      </div>

      <div className="hidden min-w-0 items-center gap-2 lg:flex">
        <span className="inline-flex items-center gap-1.5 rounded-full border border-[var(--border)] bg-[var(--surface-subtle)] px-3 py-1 text-xs font-semibold text-[var(--text-secondary)]">
          <KawaiiSparkleIcon size={14} aria-hidden="true" className="text-[var(--primary)]" />
          <span>{t('public.home.tagline')}</span>
        </span>
      </div>

      <div className="flex shrink-0 items-center gap-2">
        <button
          type="button"
          onClick={() => setTheme(isDark ? 'light' : 'dark')}
          aria-label={themeToggleLabel}
          title={themeToggleLabel}
          className="inline-flex h-10 w-10 items-center justify-center rounded-full border border-[var(--border)] bg-[var(--surface)] text-[var(--text)] shadow-xs transition-all duration-150 hover:scale-105 hover:border-[var(--border-strong)] hover:bg-[var(--primary-light-bg)] active:scale-95 focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]"
        >
          {isDark
            ? <KawaiiMoonCloudIcon size={20} aria-hidden="true" />
            : <KawaiiSunCloudIcon size={20} aria-hidden="true" />}
        </button>

        <Link
          href="/settings/notifications"
          aria-label={t('nav.notifications')}
          title={t('nav.notifications')}
          aria-current={notificationsActive ? 'page' : undefined}
          className={`inline-flex h-10 w-10 items-center justify-center rounded-full border shadow-xs transition-all duration-150 hover:scale-105 active:scale-95 focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)] ${
            notificationsActive
              ? 'border-[var(--primary)] bg-[var(--primary-light-bg)] text-[var(--primary-solid)] dark:text-[var(--primary)]'
              : 'border-[var(--border)] bg-[var(--surface)] text-[var(--text)] hover:border-[var(--border-strong)] hover:bg-[var(--primary-light-bg)]'
          }`}
        >
          <KawaiiBellIcon size={20} aria-hidden="true" />
        </Link>
      </div>
    </header>
  );
}
