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
  KawaiiSparkleIcon,
  KawaiiTagRibbonIcon,
  type KawaiiIconProps,
} from '@/components/icons/KawaiiIcons';
import AppLayout from '@/components/layout/AppLayout';
import VersionInfoButton from '@/components/layout/VersionInfoButton';
import Disclosure from '@/components/ui/Disclosure';
import { getTranslator } from '@/lib/i18n/getDictionary';
import { requireServerAuth } from '@/lib/serverAuth';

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

export default async function MorePage() {
  const user = await requireServerAuth('/more');
  const t = getTranslator();

  return (
    <AppLayout user={user}>
      <div className="mx-auto w-full max-w-4xl space-y-4">
        <div className="flex items-center gap-3">
          <span
            aria-hidden="true"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl border border-[var(--border)] bg-[var(--primary-light-bg)] shadow-xs"
          >
            <KawaiiGridBentoIcon size={24} aria-hidden="true" />
          </span>
          <div className="min-w-0 flex-1">
            <h1 className="text-2xl font-bold tracking-tight text-[var(--text)]">
              {t('mobileLegacy.more')}
            </h1>
          </div>
          <KawaiiSparkleIcon size={20} aria-hidden="true" className="shrink-0 text-[var(--primary)]" />
        </div>

        <div className="space-y-3">
          {sections.map(({ label, links }) => (
            <Disclosure key={label} name="more-section" title={t(label)}>
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4">
                {links.map(({ path, key, icon: Icon, frameClass }) => (
                  <Link
                    key={path}
                    href={path}
                    className="group flex min-h-[104px] flex-col items-center justify-center gap-2.5 rounded-2xl border border-[var(--border)] bg-[var(--surface)] p-3.5 text-center shadow-xs transition-all duration-150 hover:-translate-y-0.5 hover:border-[var(--border-strong)] hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]"
                  >
                    <span
                      aria-hidden="true"
                      className={`flex h-12 w-12 items-center justify-center rounded-2xl border shadow-xs transition-transform duration-150 group-hover:scale-105 ${frameClass}`}
                    >
                      <Icon size={25} aria-hidden="true" />
                    </span>
                    <span className="text-xs font-semibold leading-snug text-[var(--text)]">
                      {t(key)}
                    </span>
                  </Link>
                ))}
                {label === 'ux.settingsAndHelp' && <VersionInfoButton variant="tile" />}
              </div>
            </Disclosure>
          ))}
        </div>
      </div>
    </AppLayout>
  );
}
