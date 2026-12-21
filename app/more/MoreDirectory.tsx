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
import MainNavigationPersonalization from '@/components/layout/MainNavigationPersonalization';
import { PRIMARY_NAV_OPTIONS } from '@/components/layout/navigation';
import { useMainNavigation } from '@/components/layout/useMainNavigation';
import { useT } from '@/components/i18n/I18nProvider';
import { ChevronRight, Search } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';

type MoreTile = {
  path: string;
  key: string;
  icon: ComponentType<KawaiiIconProps>;
  frameClass: string;
  searchKeys?: readonly string[];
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
        path: '/finance/invoices',
        key: 'nav.invoices',
        icon: KawaiiReconcileStampIcon,
        frameClass: 'border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25',
        searchKeys: ['features.invoices.electronicInvoice', 'features.invoices.connection'],
      },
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

export default function MoreDirectory({ userId }: { userId: string }) {
  const { t } = useT();
  const { ids } = useMainNavigation(userId);
  const [query, setQuery] = useState('');
  const [largeText, setLargeText] = useState(false);
  const textScaleProbe = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    const probe = textScaleProbe.current;
    if (!probe) return;
    const measure = () => setLargeText(probe.getBoundingClientRect().width > 20);
    const observer = new ResizeObserver(measure);
    observer.observe(probe);
    measure();
    return () => observer.disconnect();
  }, []);
  const term = query.trim().toLocaleLowerCase();
  const matches = (key: string) => t(key).toLocaleLowerCase().includes(term);
  const selectedPaths = new Set<string>();
  ids.forEach(id => {
    const path = PRIMARY_NAV_OPTIONS.find(item => item.id === id)?.path;
    if (path) selectedPaths.add(path);
  });
  const secondaryPrimaryLinks: MoreTile[] = PRIMARY_NAV_OPTIONS
    .filter(item => !selectedPaths.has(item.path)
      && !sections.some(section => section.links.some(link => link.path === item.path)))
    .map(item => ({
      path: item.path,
      key: item.label,
      icon: item.icon,
      frameClass: 'border-amber-300/60 bg-amber-500/12 dark:border-amber-400/25',
    }));
  const allSections: MoreSection[] = [
    ...(secondaryPrimaryLinks.length ? [{ label: 'ux.primaryDestinations', links: secondaryPrimaryLinks }] : []),
    ...sections,
  ];
  const groups = allSections.map(({ label, links }) => ({
    label,
    links: links.filter(link => !selectedPaths.has(link.path)
      && (matches(label) || matches(link.key) || link.searchKeys?.some(matches))),
    showVersion: label === 'ux.settingsAndHelp' && (matches(label) || matches('shell.versionInfo')),
  })).filter(group => group.links.length || group.showVersion);

  return (
    <div className="mx-auto w-full max-w-3xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="page-title">{t('mobileLegacy.more')}</h1>
        <MainNavigationPersonalization userId={userId} />
      </div>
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
      {groups.map(({ label, links, showVersion }) => (
        <section key={label} className="section-card">
          <h2 className="section-card-title mb-2">{t(label)}</h2>
          <div className="more-directory-grid" data-large-text={largeText}>
            {links.map(({ path, key, icon: Icon, frameClass }) => (
              <Link key={path} href={path} className="flex min-h-12 items-center gap-2 rounded-xl px-2 py-1 text-sm font-semibold hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]">
                <span aria-hidden="true" className={`grid size-8 shrink-0 place-items-center rounded-xl ${frameClass}`}><Icon size={19} /></span>
                <span className="min-w-0 flex-1 wrap-anywhere">{t(key)}</span>
                <ChevronRight size={15} aria-hidden="true" className="shrink-0 text-[var(--text-muted)] rtl:rotate-180" />
              </Link>
            ))}
            {showVersion && <VersionInfoButton />}
          </div>
        </section>
      ))}
      <span ref={textScaleProbe} aria-hidden="true" className="pointer-events-none invisible absolute h-px w-[1rem]" />
    </div>
  );
}
