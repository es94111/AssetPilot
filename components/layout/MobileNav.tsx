'use client';

import { Ellipsis, House, Plus } from 'lucide-react';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { useT } from '@/components/i18n/I18nProvider';
import type { QuickNavId } from '@/lib/navigationPreferences';
import { activeQuickNav, MORE_PATH, QUICK_NAV } from './navigation';
import { pageIcon, SECTION_ICONS, type NavIcon } from './navIcons';
import { useShell } from './ShellContext';
import { useQuickNav } from './useQuickNav';

export function quickNavIcon(id: QuickNavId): NavIcon {
  const { section, path } = QUICK_NAV[id];
  return section ? SECTION_ICONS[section] : pageIcon(path);
}

/** 手機底部五格：首頁、自選、＋、自選、更多。＋永遠是記一筆，它是按鈕，不算分頁。 */
export default function MobileNav() {
  const pathname = usePathname();
  const { t } = useT();
  const { slots } = useQuickNav();
  const { quickAdd } = useShell();
  const active = activeQuickNav(pathname, slots);

  const link = (id: string, path: string, label: string, Icon: NavIcon) => (
    <Link
      key={id}
      href={path}
      className="dock-link"
      data-focus-key={`dock:${id}`}
      aria-current={pathname === path ? 'page' : active === id ? 'location' : undefined}
    >
      <span className="dock-icon"><Icon size={24} strokeWidth={active === id ? 2.25 : 1.75} aria-hidden="true" /></span>
      <span>{t(label)}</span>
    </Link>
  );
  const slot = (id: QuickNavId) => link(id, QUICK_NAV[id].path, QUICK_NAV[id].label, quickNavIcon(id));

  return (
    <nav className="shell-dock" aria-label={t('shell.mainNav')}>
      {link('home', '/dashboard', 'ui.shell.nav.home', House)}
      {slot(slots[0])}
      <button type="button" className="dock-add" aria-label={t('ui.shell.add')} onClick={() => quickAdd()}>
        <Plus size={26} strokeWidth={2} aria-hidden="true" />
      </button>
      {slot(slots[1])}
      {link('more', MORE_PATH, 'ui.shell.nav.more', Ellipsis)}
    </nav>
  );
}
