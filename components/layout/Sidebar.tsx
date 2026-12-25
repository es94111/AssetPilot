'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useSyncExternalStore } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import LedgerSwitcher from '@/components/features/ledgers/LedgerSwitcher';
import AccountMenu from './AccountMenu';
import { MAIN_SECTIONS, sectionOf, SETTINGS_SECTION, type NavSection } from './navigation';
import { SECTION_ICONS } from './navIcons';

const COLLAPSED_KEY = 'sidebar-collapsed';
const listeners = new Set<() => void>();
let collapsedNow: boolean | null = null;

function readCollapsed() {
  if (collapsedNow === null) {
    try {
      collapsedNow = window.localStorage.getItem(COLLAPSED_KEY) === '1';
    } catch {
      collapsedNow = false;
    }
  }
  return collapsedNow;
}

function setCollapsed(next: boolean) {
  collapsedNow = next;
  try {
    window.localStorage.setItem(COLLAPSED_KEY, next ? '1' : '0');
  } catch {
    // 瀏覽器不給存時，這次開啟期間仍然有效。
  }
  listeners.forEach(listener => listener());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

/** 電腦 240 寬，平板與收合時 80 寬。兩種寬度是同一份內容，只差樣式。 */
export default function Sidebar() {
  const pathname = usePathname();
  const { t } = useT();
  const collapsed = useSyncExternalStore(subscribe, readCollapsed, () => false);
  const active = sectionOf(pathname)?.id;

  const link = (section: NavSection) => {
    const Icon = SECTION_ICONS[section.id];
    return (
      <Link
        key={section.id}
        href={section.path}
        className="side-link"
        data-focus-key={`side:${section.id}`}
        aria-current={pathname === section.path ? 'page' : active === section.id ? 'location' : undefined}
      >
        <Icon size={20} strokeWidth={1.75} aria-hidden="true" />
        <span>{t(section.label)}</span>
      </Link>
    );
  };

  return (
    <aside className="shell-side" data-collapsed={collapsed || undefined}>
      <Link href="/dashboard" className="side-brand" aria-label="AssetPilot" tabIndex={-1}>
        <img src="/logo.svg" width="36" height="36" alt="" decoding="sync" />
        <span>AssetPilot</span>
      </Link>
      <LedgerSwitcher place="side" />
      <nav className="side-nav" aria-label={t('shell.mainNav')}>
        {MAIN_SECTIONS.map(link)}
        <span className="side-gap" />
        <div className="side-foot">
          {link(SETTINGS_SECTION)}
          <AccountMenu collapsed={collapsed} onCollapse={setCollapsed} />
        </div>
      </nav>
    </aside>
  );
}
