import Link from 'next/link';
import { ArrowRight } from 'lucide-react';
import {
  KawaiiBellIcon,
  KawaiiBudgetJarIcon,
  KawaiiCalendarSakuraIcon,
  KawaiiGoalStarIcon,
  KawaiiLedgerBookIcon,
  KawaiiReportPieIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';
import type { DashboardResponse } from '@/lib/dashboardHelpers';
import type { TranslateFn } from '@/lib/i18n/translate';
import { buildDashboardModules } from './DashboardModules';

export function DashboardBody({ data, locale, t }: { data: DashboardResponse; locale: string; t: TranslateFn }) {
  const { modules, firstAttention, generatedAtLabel, reportsHref } = buildDashboardModules(data, locale, t);
  const layout = data.preferences.layout;
  const quickActions = [
    { href: '/finance/transactions', label: t('nav.transactions'), icon: KawaiiLedgerBookIcon, surface: 'var(--primary-light-bg)' },
    { href: '/finance/accounts', label: t('nav.accounts'), icon: KawaiiWalletIcon, surface: 'var(--net-bg)' },
    { href: '/finance/budget', label: t('nav.budget'), icon: KawaiiBudgetJarIcon, surface: 'var(--expense-bg)' },
    { href: '/finance/goals', label: t('nav.goals'), icon: KawaiiGoalStarIcon, surface: 'var(--income-bg)' },
    { href: '/finance/calendar', label: t('nav.calendar'), icon: KawaiiCalendarSakuraIcon, surface: 'var(--primary-light-bg)' },
  ];
  const visibleModules = layout.moduleOrder.filter(id => !layout.hiddenModules.includes(id));

  return (
    <>
      <div className="space-y-3">
        {firstAttention && (
          <Link href={firstAttention.href} className="flex min-h-12 items-center gap-3 rounded-2xl border border-[var(--warning-border)] bg-[var(--warning-bg)] px-4 py-2 text-sm text-[var(--today-text)] hover:underline">
            <KawaiiBellIcon size={20} aria-hidden="true" />
            <span className="min-w-0 flex-1"><strong>{t('dashboard.attention.title')}</strong> · {firstAttention.label}</span>
            <ArrowRight size={16} aria-hidden="true" />
          </Link>
        )}

        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-2">
            {quickActions.map(({ href, label, icon: Icon, surface }) => (
              <Link
                key={href}
                href={href}
                className="inline-flex min-h-10 items-center gap-2 rounded-2xl border border-[var(--border)] px-3 py-1.5 text-xs font-semibold transition-colors hover:border-[var(--border-strong)] sm:text-sm"
                style={{ background: 'var(--surface)', color: 'var(--text)' }}
              >
                <span className="flex h-6 w-6 items-center justify-center rounded-lg" style={{ background: surface }} aria-hidden="true">
                  <Icon size={15} />
                </span>
                <span>{label}</span>
              </Link>
            ))}
          </div>
          <Link href={reportsHref} className="inline-flex min-h-11 items-center gap-2 rounded-xl px-3 text-sm font-semibold text-primary underline-offset-4 hover:underline">
            <KawaiiReportPieIcon size={17} aria-hidden="true" />
            {t('ux.viewReports')} <ArrowRight size={16} aria-hidden="true" />
          </Link>
        </div>
      </div>

      <p className="text-xs text-[var(--text-muted)]">{t('dashboard.dataStatus.queriedAt', { time: generatedAtLabel })}</p>
      <div className="dashboard-module-grid grid gap-4 xl:grid-cols-2">
        {visibleModules.map(id => (
          <div key={id} data-dashboard-module={id} className={id === 'summary' || id === 'heatmap' || id === 'recent' ? 'xl:col-span-2' : undefined}>
            {modules[id]}
          </div>
        ))}
      </div>
    </>
  );
}
