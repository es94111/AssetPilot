'use client';

import { BookOpen, CircleHelp, Download, History, Search, Settings2 } from 'lucide-react';
import Link from 'next/link';
import { useInstall } from '@/components/features/pwa/install';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { MAIN_SECTIONS, SETTINGS_SECTION, type NavSection } from '@/components/layout/navigation';
import { pageIcon, type NavIcon } from '@/components/layout/navIcons';
import PageHeader from '@/components/layout/PageHeader';
import { useShell } from '@/components/layout/ShellContext';
import ThemeSwitch from '@/components/layout/ThemeSwitch';
import { useIsAdmin } from '@/components/layout/useIsAdmin';
import VersionInfoButton from '@/components/layout/VersionInfoButton';

type Item = { path: string; label: string; icon: NavIcon };

const ABOUT: readonly Item[] = [
  { path: '/api-credits', label: 'ui.shell.more.credits', icon: CircleHelp },
  { path: '/privacy', label: 'ui.shell.more.privacy', icon: CircleHelp },
  { path: '/terms', label: 'ui.shell.more.terms', icon: CircleHelp },
];

/** 「更多」：全部的頁面依區分組。電腦從帳號選單進來。 */
export default function MoreDirectory() {
  const { t } = useT();
  const { setPanel } = useShell();
  const admin = useIsAdmin();
  const install = useInstall();

  const itemsOf = (section: NavSection): Item[] => section.tabs.length
    ? section.tabs.filter(item => admin || !item.admin).map(item => ({ path: item.path, label: item.label, icon: pageIcon(item.path) }))
    : [{ path: section.path, label: section.label, icon: pageIcon(section.path) }];

  // 首頁和帳戶各只有一頁，放在一起，才不會變成兩張空空的卡。
  const [home, transactions, accounts, ...rest] = MAIN_SECTIONS;
  const groups = [
    { id: 'bookkeeping', title: 'ux.bookkeeping', items: [...itemsOf(home), ...itemsOf(transactions), ...itemsOf(accounts)] },
    ...rest.map(section => ({ id: section.id, title: section.label, items: itemsOf(section) })),
    { id: 'settings', title: SETTINGS_SECTION.label, items: itemsOf(SETTINGS_SECTION) },
  ];

  return (
    <div className="more-page">
      <PageHeader
        title={t('ui.shell.more.title')}
        tabs={false}
        actions={(
          <Button type="button" variant="outline" className="more-edit" onClick={() => setPanel('quickNav')}>
            <Settings2 size={18} strokeWidth={1.75} aria-hidden="true" />{t('ui.shell.quickNav.edit')}
          </Button>
        )}
      />
      <button type="button" className="more-search" onClick={() => setPanel('search')}>
        <Search size={20} strokeWidth={1.75} aria-hidden="true" />{t('ui.shell.search.placeholder')}
      </button>
      {groups.map(group => (
        <section key={group.id} aria-labelledby={`more-${group.id}`}>
          <h2 id={`more-${group.id}`}>{t(group.title)}</h2>
          <Items items={group.items}>
            {group.id === 'settings' && install && (
              <button type="button" className="more-item" onClick={() => void install()}>
                <Download size={20} strokeWidth={1.75} aria-hidden="true" /><span>{t('ui.shell.install.menu')}</span>
              </button>
            )}
          </Items>
          {group.id === 'settings' && <ThemeSwitch />}
        </section>
      ))}
      <section aria-labelledby="more-about">
        <h2 id="more-about">{t('ui.shell.more.about')}</h2>
        <Items items={ABOUT}>
          <button type="button" className="more-item" onClick={() => setPanel('guide')}>
            <BookOpen size={20} strokeWidth={1.75} aria-hidden /><span>{t('ui.guide.title')}</span>
          </button>
          <VersionInfoButton icon={History} />
        </Items>
      </section>
    </div>
  );
}

function Items({ items, children }: { items: readonly Item[]; children?: React.ReactNode }) {
  const { t } = useT();
  return (
    <div className="more-grid">
      {items.map(({ path, label, icon: Icon }) => (
        <Link key={path} href={path} className="more-item">
          <Icon size={20} strokeWidth={1.75} aria-hidden="true" /><span>{t(label)}</span>
        </Link>
      ))}
      {children}
    </div>
  );
}
