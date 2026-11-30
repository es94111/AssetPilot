'use client';

import Link from 'next/link';
import { PanelLeftClose, PanelLeftOpen } from 'lucide-react';
import { usePathname } from 'next/navigation';
import { useEffect, useState } from 'react';
import { KawaiiPilotMascot, KawaiiSparkleIcon } from '@/components/icons/KawaiiIcons';
import { useT } from '@/components/i18n/I18nProvider';
import LedgerSwitcher from '@/components/features/ledgers/LedgerSwitcher';
import { activeMainSection, MAIN_NAV } from './navigation';

const SIDEBAR_COLLAPSED_KEY = 'sidebar-collapsed';

export default function Sidebar() {
  const pathname = usePathname();
  const { t } = useT();
  const [collapsed, setCollapsed] = useState(false);
  const activeSection = activeMainSection(pathname);

  useEffect(() => {
    try {
      setCollapsed(window.localStorage.getItem(SIDEBAR_COLLAPSED_KEY) === '1');
    } catch {
      // Storage can be unavailable in a private browser session.
    }
  }, []);

  const toggleLabel = t(collapsed ? 'shell.expandSidebar' : 'shell.collapseSidebar');
  return (
    <aside
      data-collapsed={collapsed}
      className="app-sidebar hidden min-h-dvh w-64 shrink-0 flex-col border-e border-[var(--border)] bg-[var(--surface)] transition-[width] duration-200 lg:flex lg:data-[collapsed=true]:w-[4.75rem]"
    >
      <div className={`flex min-h-[4.25rem] items-center gap-3 border-b border-[var(--border)] px-3.5 ${collapsed ? 'justify-center px-2' : ''}`}>
        <Link
          href="/dashboard"
          aria-label={collapsed ? 'AssetPilot' : undefined}
          className="group flex min-w-0 items-center gap-2.5 rounded-2xl p-1 transition-transform duration-150 hover:scale-[1.02] focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]"
        >
          <span className="relative flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl border border-[var(--border)] bg-[var(--primary-light-bg)] shadow-xs">
            <KawaiiPilotMascot size={34} aria-hidden="true" />
          </span>
          {!collapsed && (
            <span className="min-w-0">
              <span className="flex items-center gap-1 text-base font-extrabold tracking-tight text-[var(--text)]">
                AssetPilot
                <KawaiiSparkleIcon size={14} aria-hidden="true" className="text-[var(--primary)]" />
              </span>
              <span className="block truncate text-[11px] font-medium text-[var(--text-secondary)]">
                {t('public.home.tagline')}
              </span>
            </span>
          )}
        </Link>
      </div>
      {pathname !== '/settings/ledgers' && <LedgerSwitcher compact={collapsed} />}
      <nav className="flex-1 space-y-1.5 px-3 py-4" aria-label={t('shell.mainNav')}>
        {MAIN_NAV.map(({ id, path, label, icon: Icon }) => {
          const isActive = pathname === path || activeSection === id;
          return (
            <Link
              key={id}
              href={path}
              aria-current={pathname === path ? 'page' : activeSection === id ? 'location' : undefined}
              aria-label={collapsed ? t(label) : undefined}
              title={collapsed ? t(label) : undefined}
              className={`nav-link min-h-11 gap-3 rounded-2xl ${collapsed ? 'justify-center px-0' : ''}`}
            >
              <span
                aria-hidden="true"
                className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-xl transition-colors ${
                  isActive
                    ? 'bg-[var(--surface)]/80 shadow-xs'
                    : 'bg-[var(--surface-subtle)]/70'
                }`}
              >
                <Icon size={19} aria-hidden="true" />
              </span>
              {!collapsed && <span className="min-w-0 flex-1 truncate">{t(label)}</span>}
            </Link>
          );
        })}
      </nav>
      <div className="border-t border-[var(--border)] p-3">
        <button
          type="button"
          className={`nav-link min-h-11 w-full gap-2.5 rounded-2xl text-start ${collapsed ? 'justify-center px-0' : ''}`}
          title={toggleLabel}
          aria-label={toggleLabel}
          aria-expanded={!collapsed}
          onClick={() => {
            const next = !collapsed;
            setCollapsed(next);
            try {
              window.localStorage.setItem(SIDEBAR_COLLAPSED_KEY, next ? '1' : '0');
            } catch {
              // Keep the current preference for this session.
            }
          }}
        >
          {collapsed ? <PanelLeftOpen size={18} aria-hidden="true" /> : <PanelLeftClose size={18} aria-hidden="true" />}
          {!collapsed && <span>{toggleLabel}</span>}
        </button>
      </div>
    </aside>
  );
}
