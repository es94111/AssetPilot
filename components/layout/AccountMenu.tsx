'use client';

import { Popover } from '@base-ui/react/popover';
import { BookOpen, CircleUserRound, LayoutGrid, PanelLeftClose, PanelLeftOpen, UserRound } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { MORE_PATH } from './navigation';
import { useShell } from './ShellContext';
import ThemeSwitch from './ThemeSwitch';

/** 側欄右下角的選單。日夜切換之後會移到設定，在那之前先放這裡，原本的使用者才找得到。 */
export default function AccountMenu({ collapsed, onCollapse }: { collapsed: boolean; onCollapse: (collapsed: boolean) => void }) {
  const { t } = useT();
  const { setPanel } = useShell();
  const [open, setOpen] = useState(false);
  const Collapse = collapsed ? PanelLeftOpen : PanelLeftClose;
  return (
    <Popover.Root open={open} onOpenChange={setOpen}>
      <Popover.Trigger className="shell-icon" aria-label={t('ui.shell.account')} title={t('ui.shell.account')}>
        <CircleUserRound size={20} strokeWidth={1.75} aria-hidden="true" />
      </Popover.Trigger>
      <Popover.Portal>
        <Popover.Positioner side="top" align="start" sideOffset={8} collisionPadding={12} className="shell-menu-place">
          <Popover.Popup className="shell-menu" aria-label={t('ui.shell.account')}>
            <ThemeSwitch />
            <Link href="/settings/account" className="shell-menu-item" onClick={() => setOpen(false)}>
              <UserRound size={20} strokeWidth={1.75} aria-hidden="true" />{t('nav.account')}
            </Link>
            <button type="button" className="shell-menu-item" onClick={() => { setOpen(false); setPanel('guide'); }}>
              <BookOpen size={20} strokeWidth={1.75} aria-hidden />{t('ui.guide.title')}
            </button>
            <Link href={MORE_PATH} className="shell-menu-item" onClick={() => setOpen(false)}>
              <LayoutGrid size={20} strokeWidth={1.75} aria-hidden="true" />{t('ui.shell.more.title')}
            </Link>
            <button type="button" className="shell-menu-item is-collapse" onClick={() => { onCollapse(!collapsed); setOpen(false); }}>
              <Collapse size={20} strokeWidth={1.75} aria-hidden="true" />{t(collapsed ? 'ui.shell.expand' : 'ui.shell.collapse')}
            </button>
          </Popover.Popup>
        </Popover.Positioner>
      </Popover.Portal>
    </Popover.Root>
  );
}
