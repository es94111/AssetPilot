'use client';

import Link from 'next/link';
import type { ComponentType } from 'react';
import {
  KawaiiBankBuildingIcon,
  KawaiiBellIcon,
  KawaiiBudgetJarIcon,
  KawaiiCalendarSakuraIcon,
  KawaiiCoinBadge,
  KawaiiExportTrayIcon,
  KawaiiGoalStarIcon,
  KawaiiGridBentoIcon,
  KawaiiInfoBoardIcon,
  KawaiiLedgerBookIcon,
  KawaiiReconcileStampIcon,
  KawaiiRecurringLoopIcon,
  KawaiiReportPieIcon,
  KawaiiSettingsFlowerIcon,
  KawaiiTagRibbonIcon,
  type KawaiiIconProps,
} from '@/components/icons/KawaiiIcons';
import VersionInfoButton from '@/components/layout/VersionInfoButton';
import Disclosure from '@/components/ui/Disclosure';
import { useT } from '@/components/i18n/I18nProvider';
import { ChevronRight, Search } from 'lucide-react';
import { useState } from 'react';

type MoreTile = {
  path: string;
  key: string;
  icon: ComponentType<KawaiiIconProps>;
  frameClass: string;
};

type MoreSection = {
  label: string;
  links: readonly MoreTile[];
};

const sections: readonly MoreSection[] = [
  {
    label: 'ux.ledgerTools',
    links: [
      {
        path: '/settings/ledgers',
        key: 'nav.ledgers',
        icon: KawaiiLedgerBookIcon,
        frameClass: 'border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25',
      },
      {
        path: '/finance/accounts',
        key: 'nav.accounts',
        icon: KawaiiBankBuildingIcon,
        frameClass: 'border-sky-300/60 bg-sky-500/12 dark:border-sky-400/25',
      },
      {
        path: '/finance/categories',
        key: 'nav.categories',
        icon: KawaiiGridBentoIcon,
        frameClass: 'border-pink-300/60 bg-pink-500/12 dark:border-pink-400/25',
      },
      {
        path: '/finance/tags',
        key: 'nav.tags',
        icon: KawaiiTagRibbonIcon,
        frameClass: 'border-violet-300/60 bg-violet-500/12 dark:border-violet-400/25',
      },
      {
        path: '/finance/recurring',
        key: 'nav.recurring',
        icon: KawaiiRecurringLoopIcon,
        frameClass: 'border-emerald-300/60 bg-emerald-500/12 dark:border-emerald-400/25',
      },
      {
        path: '/finance/calendar',
        key: 'nav.calendar',
        icon: KawaiiCalendarSakuraIcon,
        frameClass: 'border-rose-300/60 bg-rose-500/12 dark:border-rose-400/25',
      },
      {
        path: '/finance/invoices',
        key: 'nav.invoices',
        icon: KawaiiReconcileStampIcon,
        frameClass: 'border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25',
      },
      {
        path: '/finance/reconciliation',
        key: 'nav.reconciliation',
        icon: KawaiiReconcileStampIcon,
        frameClass: 'border-orange-300/60 bg-orange-500/12 dark:border-orange-400/25',
      },
    ],
  },
  {
    label: 'ux.budgetsAndReports',
    links: [
      {
        path: '/finance/budget',
        key: 'nav.budget',
        icon: KawaiiBudgetJarIcon,
        frameClass: 'border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25',
      },
      {
        path: '/finance/goals',
        key: 'nav.goals',
        icon: KawaiiGoalStarIcon,
        frameClass: 'border-yellow-400/60 bg-yellow-500/14 dark:border-yellow-400/25',
      },
      {
        path: '/finance/reports',
        key: 'nav.reports',
        icon: KawaiiReportPieIcon,
        frameClass: 'border-sky-300/60 bg-sky-500/12 dark:border-sky-400/25',
      },
      {
        path: '/finance/info-board',
        key: 'nav.infoBoard',
        icon: KawaiiInfoBoardIcon,
        frameClass: 'border-emerald-300/60 bg-emerald-500/12 dark:border-emerald-400/25',
      },
    ],
  },
  {
    label: 'ux.settingsAndHelp',
    links: [
      {
        path: '/settings/account',
        key: 'settings.title',
        icon: KawaiiSettingsFlowerIcon,
        frameClass: 'border-violet-300/60 bg-violet-500/12 dark:border-violet-400/25',
      },
      {
        path: '/settings/notifications',
        key: 'nav.notifications',
        icon: KawaiiBellIcon,
        frameClass: 'border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25',
      },
      {
        path: '/settings/export',
        key: 'nav.exportImport',
        icon: KawaiiExportTrayIcon,
        frameClass: 'border-sky-300/60 bg-sky-500/12 dark:border-sky-400/25',
      },
      {
        path: '/api-credits',
        key: 'nav.apiCredits',
        icon: KawaiiCoinBadge,
        frameClass: 'border-pink-300/60 bg-pink-500/12 dark:border-pink-400/25',
      },
    ],
  },
];

export default function MoreDirectory() {
  const { t } = useT();
  const [query, setQuery] = useState('');
  const term = query.trim().toLocaleLowerCase();
  const matches = (key: string) => t(key).toLocaleLowerCase().includes(term);
  const groups = sections.map(({ label, links }) => ({
    label,
    links: links.filter(link => matches(label) || matches(link.key)),
    showVersion: label === 'ux.settingsAndHelp' && (matches(label) || matches('shell.versionInfo')),
  })).filter(group => group.links.length || group.showVersion);

  return (
    <div className="mx-auto w-full max-w-3xl space-y-4">
      <h1 className="page-title">{t('mobileLegacy.more')}</h1>
      <label className="relative block">
        <span className="sr-only">{t('ux.findTool')}</span>
        <Search size={19} aria-hidden="true" className="pointer-events-none absolute start-4 top-1/2 -translate-y-1/2 text-[var(--text-muted)]" />
        <input type="search" value={query} onChange={e => setQuery(e.target.value)} placeholder={t('ux.findTool')}
          className="min-h-12 w-full rounded-2xl border border-[var(--border-strong)] bg-[var(--surface)] ps-11 pe-4 text-[var(--text)]" />
      </label>
      <p role="status" className={term && !groups.length ? 'empty-hint py-6' : 'sr-only'}>
        {term && (groups.length
          ? t('ux.toolMatches', { count: groups.reduce((sum, group) => sum + group.links.length + Number(group.showVersion), 0) })
          : t('ux.noToolMatches'))}
      </p>
      {groups.map(({ label, links, showVersion }) => {
        const items = (
          <div className="grid gap-x-4 sm:grid-cols-2">
            {links.map(({ path, key, icon: Icon, frameClass }) => (
              <Link key={path} href={path} className="group flex min-h-14 items-center gap-3 rounded-xl px-2 text-sm font-semibold hover:bg-[var(--surface-hover)]">
                <span aria-hidden="true" className={`grid size-9 shrink-0 place-items-center rounded-xl ${frameClass}`}><Icon size={21} /></span>
                <span className="min-w-0 flex-1">{t(key)}</span>
                <ChevronRight size={15} aria-hidden="true" className="text-[var(--text-muted)]" />
              </Link>
            ))}
            {showVersion && <VersionInfoButton />}
          </div>
        );
        if (term) return (
          <section key={label} className="section-card">
            <h2 className="section-card-title">{t(label)}</h2>{items}
          </section>
        );
        return (
          <Disclosure key={label} name="more-section" title={
            <span className="block py-1">
              <span className="block text-base">{t(label)}</span>
              <span className="mt-0.5 block text-sm font-normal text-[var(--text-secondary)]">
                {links.slice(0, 3).map(link => t(link.key)).join('、')}
              </span>
            </span>
          }>{items}</Disclosure>
        );
      })}
    </div>
  );
}
