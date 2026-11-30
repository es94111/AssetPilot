import { DEFAULT_LOCALE } from '@/lib/i18n/config';
import type { CSSProperties, ReactNode } from 'react';
import Link from 'next/link';
import {
  ArrowRight,
  ArrowUpRight,
  Clock3,
  ShieldAlert,
  TrendingDown,
  TrendingUp,
} from 'lucide-react';
import {
  KawaiiBankBuildingIcon,
  KawaiiBellIcon,
  KawaiiBudgetJarIcon,
  KawaiiCalendarSakuraIcon,
  KawaiiCategoryIcon,
  KawaiiCoinBadge,
  KawaiiEmptyState,
  KawaiiExpenseBerryIcon,
  KawaiiGoalStarIcon,
  KawaiiIncomeLeafIcon,
  KawaiiLedgerBookIcon,
  KawaiiNetCrownIcon,
  KawaiiPilotMascot,
  KawaiiRecurringLoopIcon,
  KawaiiReportPieIcon,
  KawaiiShieldCheckIcon,
  KawaiiSparkleIcon,
  KawaiiStockSproutIcon,
  KawaiiTagRibbonIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';
import AppLayout from '@/components/layout/AppLayout';
import DashboardRecordLink from '@/components/features/transactions/DashboardRecordLink';
import Disclosure from '@/components/ui/Disclosure';
import { getDashboardData } from '@/lib/dashboardHelpers';
import {
  DEFAULT_DASHBOARD_LAYOUT,
  normalizeDashboardLayout,
  type DashboardModuleId,
} from '@/lib/dashboardPreferences';
import { getTranslator } from '@/lib/i18n/getDictionary';
import { localeTag } from '@/lib/i18n/localeTag';
import { requireServerAuth } from '@/lib/serverAuth';
import { DashboardFilters } from './components/DashboardFilters';
import { DashboardPersonalization } from './components/DashboardPersonalization';
import { SavingsScenario } from './components/SavingsScenario';

function fmtMoney(value: number | string, locale: string, currency = 'TWD') {
  const amount = (Number(value) || 0).toLocaleString(localeTag(locale), {
    minimumFractionDigits: 0,
    maximumFractionDigits: currency === 'TWD' ? 0 : 2,
  });
  return currency === 'TWD' ? `NT$ ${amount}` : `${currency} ${amount}`;
}

function fmtMonth(value: string, locale: string) {
  const match = /^(\d{4})-(\d{2})$/.exec(value || '');
  if (!match) return value;
  return new Intl.DateTimeFormat(localeTag(locale), { year: 'numeric', month: 'long' })
    .format(new Date(Number(match[1]), Number(match[2]) - 1, 1));
}

function fmtDate(value: string, locale: string) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value || '');
  if (!match) return value;
  return new Intl.DateTimeFormat(localeTag(locale), {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    timeZone: 'UTC',
  }).format(new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]))));
}

function percentOf(total: number, value: number) {
  if (!total) return 0;
  return Math.max(4, Math.round((value / total) * 100));
}

function percentLabel(total: number, value: number) {
  return total ? `${((value / total) * 100).toFixed(1)}%` : '0.0%';
}

function dashboardMonthRange(yearMonth: string) {
  const [year, month] = yearMonth.split('-').map(Number);
  const lastDay = new Date(year, month, 0).getDate();
  return { from: `${yearMonth}-01`, to: `${yearMonth}-${String(lastDay).padStart(2, '0')}` };
}

function transactionHref(yearMonth: string, type: 'income' | 'expense') {
  const { from, to } = dashboardMonthRange(yearMonth);
  return `/finance/transactions?${new URLSearchParams({ type, dateFrom: from, dateTo: to })}`;
}

function comparisonTransactionHref(
  type: 'income' | 'expense',
  categoryId: string | null,
  dateFrom: string,
  dateTo: string
) {
  const params = new URLSearchParams({ type, dateFrom, dateTo });
  if (categoryId) params.set('categoryId', categoryId);
  else params.set('categoryId', '__uncategorized__');
  return `/finance/transactions?${params}`;
}

function groupCategoryRows(rows: any[], uncategorizedLabel: string) {
  const groups = new Map<string, any>();
  rows.forEach((row, index) => {
    const parentName = row.parentName || row.name || uncategorizedLabel;
    const parentId = row.parentId || `parent-${parentName}-${index}`;
    if (!groups.has(parentId)) {
      groups.set(parentId, {
        parentId,
        parentName,
        parentColor: row.parentColor || row.color || 'var(--text-muted)',
        total: 0,
        children: [],
      });
    }
    const group = groups.get(parentId);
    const amount = Number(row.total) || 0;
    group.total += amount;
    group.children.push({
      name: row.name || parentName,
      color: row.color || row.parentColor || 'var(--text-muted)',
      total: amount,
    });
  });
  return Array.from(groups.values()).sort((a, b) => b.total - a.total);
}

export default async function DashboardPage(props: { searchParams: Promise<{ month?: string }> }) {
  const [user, searchParams] = await Promise.all([
    requireServerAuth(),
    props.searchParams,
  ]);
  const locale = DEFAULT_LOCALE;
  const t = getTranslator();
  const data = await getDashboardData(user, searchParams.month);
  const dashboardMonth = fmtMonth(data.yearMonth, locale);
  const reportsHref = `/finance/reports?${new URLSearchParams({ period: 'custom', ...dashboardMonthRange(data.yearMonth) })}`;

  const expenseRows = Array.isArray(data.catBreakdown) ? data.catBreakdown : [];
  const expenseGroups = groupCategoryRows(expenseRows, t('dashboard.uncategorized'));
  const incomeRows = Array.isArray(data.incomeCatBreakdown) ? data.incomeCatBreakdown : [];
  const recentRows = Array.isArray(data.recent) ? data.recent : [];
  const totalExpense = Number(data.expense) || 0;
  const totalIncome = Number(data.income) || 0;
  const net = Number(data.net) || 0;
  const dataStatus = data.dataStatus || { generatedAt: Date.now(), unpricedHoldingCount: 0 };
  const attentionStatus = data.attention || {
    recurringNeedsAttentionCount: 0,
    uncategorizedTransactionCount: 0,
    uncategorizedAmount: 0,
  };
  const layout = normalizeDashboardLayout(data.preferences?.layout || DEFAULT_DASHBOARD_LAYOUT);
  const comparison = data.comparison;
  const portfolio = data.portfolioHealth;
  const cashOutlook = data.cashOutlook;
  const goalReminders = Array.isArray(data.goalReminders) ? data.goalReminders : [];
  const cashOutlookActionHref = (cashOutlook?.startingBalance ?? 0) < 0 && cashOutlook?.firstShortfallDate === cashOutlook?.today
    ? '/finance/accounts'
    : '/finance/recurring';
  const generatedAtLabel = new Intl.DateTimeFormat(localeTag(locale), {
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(dataStatus.generatedAt));

  const attentionItems = [
    cashOutlook?.firstShortfallDate ? {
      key: 'cash-shortfall', icon: ShieldAlert,
      label: t('dashboard.cashOutlook.attentionShortfall', {
        date: fmtDate(cashOutlook.firstShortfallDate, locale),
        amount: fmtMoney(Math.abs(cashOutlook.firstShortfallBalance || 0), locale),
      }),
      href: cashOutlookActionHref,
    } : null,
    attentionStatus.recurringNeedsAttentionCount > 0 ? {
      key: 'recurring', icon: KawaiiRecurringLoopIcon,
      label: t('dashboard.attention.recurring', { count: attentionStatus.recurringNeedsAttentionCount }),
      href: '/finance/recurring',
    } : null,
    attentionStatus.uncategorizedTransactionCount > 0 ? {
      key: 'uncategorized', icon: KawaiiTagRibbonIcon,
      label: t('dashboard.attention.uncategorized', {
        count: attentionStatus.uncategorizedTransactionCount,
        amount: fmtMoney(attentionStatus.uncategorizedAmount, locale),
      }),
      href: transactionHref(data.yearMonth, 'expense').replace('type=expense', 'categoryId=__uncategorized__'),
    } : null,
    dataStatus.unpricedHoldingCount > 0 ? {
      key: 'unpriced', icon: KawaiiStockSproutIcon,
      label: t('dashboard.attention.unpriced', { count: dataStatus.unpricedHoldingCount }),
      href: '/stocks/portfolio',
    } : null,
  ].filter((item): item is NonNullable<typeof item> => item !== null).slice(0, 3);
  const assetCards = [
    {
      label: t('dashboard.kpi.bankAccounts'), value: fmtMoney(data.bankBalance, locale),
      href: '/finance/accounts', icon: KawaiiBankBuildingIcon, tone: 'var(--primary)', surface: 'var(--primary-light-bg)',
    },
    {
      label: t('dashboard.kpi.stockMarketValue'),
      value: portfolio?.unavailableReason === 'mixedCurrencies'
        ? '—'
        : fmtMoney(data.stockMarketValue, locale, portfolio?.currency || 'TWD'),
      href: '/stocks/portfolio', icon: KawaiiStockSproutIcon, tone: 'var(--net)', surface: 'var(--net-bg)',
    },
  ];
  const quickActions = [
    { href: '/finance/transactions', label: t('nav.transactions'), icon: KawaiiLedgerBookIcon, surface: 'var(--primary-light-bg)' },
    { href: '/finance/accounts', label: t('nav.accounts'), icon: KawaiiWalletIcon, surface: 'var(--net-bg)' },
    { href: '/finance/budget', label: t('nav.budget'), icon: KawaiiBudgetJarIcon, surface: 'var(--expense-bg)' },
    { href: '/finance/goals', label: t('nav.goals'), icon: KawaiiGoalStarIcon, surface: 'var(--income-bg)' },
    { href: '/finance/calendar', label: t('nav.calendar'), icon: KawaiiCalendarSakuraIcon, surface: 'var(--primary-light-bg)' },
  ];

  const modules: Record<DashboardModuleId, ReactNode> = {
    assets: (
      <section key="assets" className="dashboard-asset-grid grid gap-4 md:grid-cols-2 xl:col-span-2" aria-label={t('dashboard.personalize.modules.assets')}>
        {assetCards.map(({ label, value, href, icon: Icon, tone, surface }) => (
          <Link key={href} href={href} className="dashboard-asset-card group flex min-h-32 items-center gap-4 rounded-2xl border p-5 shadow-sm" style={{ background: 'var(--surface-glass)', borderColor: 'var(--glass-border)' }}>
            <span className="flex h-13 w-13 shrink-0 items-center justify-center rounded-2xl shadow-xs" style={{ background: surface, color: tone }}><Icon size={26} aria-hidden="true" /></span>
            <span className="min-w-0 flex-1">
              <span className="block text-sm font-medium" style={{ color: 'var(--text-secondary)' }}>{label}</span>
              <strong className="mt-1 block truncate text-2xl font-bold tracking-tight tabular-nums" style={{ color: 'var(--text)' }}>{value}</strong>
            </span>
            <ArrowRight size={19} className="shrink-0 transition-transform group-hover:translate-x-1" style={{ color: 'var(--text-muted)' }} aria-hidden="true" />
          </Link>
        ))}
      </section>
    ),
    attention: (
      <section key="attention" className="section-card" aria-labelledby="dashboard-attention-title">
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: attentionItems.length ? 'var(--expense-bg)' : 'var(--income-bg)' }} aria-hidden="true">
              {attentionItems.length ? <KawaiiBellIcon size={22} /> : <KawaiiShieldCheckIcon size={22} />}
            </span>
            <div>
              <h2 id="dashboard-attention-title" className="section-card-title">{t('dashboard.attention.title')}</h2>
              <p className="mt-0.5 inline-flex items-center gap-1.5 text-xs" style={{ color: 'var(--text-muted)' }}><Clock3 size={14} aria-hidden="true" />{t('dashboard.dataStatus.queriedAt', { time: generatedAtLabel })}</p>
            </div>
          </div>
          <KawaiiSparkleIcon size={20} style={{ color: attentionItems.length ? 'var(--expense)' : 'var(--income)' }} aria-hidden="true" />
        </div>
        {attentionItems.length === 0 ? (
          <div className="flex min-h-36 flex-col items-center justify-center rounded-2xl border border-dashed px-4 py-6 text-center" style={{ borderColor: 'var(--border)' }}>
            <KawaiiEmptyState variant="cat" size={88} className="mb-2" aria-hidden="true" />
            <p className="text-sm font-semibold" style={{ color: 'var(--text)' }}>{t('dashboard.attention.allClear')}</p>
          </div>
        ) : (
          <ul className="space-y-2">{attentionItems.map(({ key, icon: Icon, label, href }) => (
            <li key={key}><Link href={href} className="group flex min-h-14 items-center gap-3 rounded-2xl border px-3 py-2.5 transition-colors hover:bg-primary/5" style={{ borderColor: 'var(--border)' }}>
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)', color: 'var(--expense)' }}><Icon size={20} aria-hidden="true" /></span>
              <span className="min-w-0 flex-1 text-sm font-medium" style={{ color: 'var(--text)' }}>{label}</span>
              <ArrowRight size={17} className="shrink-0 transition-transform group-hover:translate-x-1" style={{ color: 'var(--text-muted)' }} aria-hidden="true" />
            </Link></li>
          ))}</ul>
        )}
      </section>
    ),
    whyChanged: (
      <section key="whyChanged" className="section-card" aria-labelledby="dashboard-change-title">
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
              <KawaiiReportPieIcon size={22} />
            </span>
            <div>
              <h2 id="dashboard-change-title" className="section-card-title">{t('dashboard.comparison.title')}</h2>
              <p className="mt-0.5 text-sm" style={{ color: 'var(--text-muted)' }}>
                {comparison?.window
                  ? t(comparison.window.mode === 'monthToDate' ? 'dashboard.comparison.mtd' : 'dashboard.comparison.full', {
                    currentStart: fmtDate(comparison.window.currentStart, locale),
                    currentEnd: fmtDate(comparison.window.currentEnd, locale),
                    previousStart: fmtDate(comparison.window.previousStart, locale),
                    previousEnd: fmtDate(comparison.window.previousEnd, locale),
                  })
                  : t('dashboard.comparison.unavailable')}
              </p>
            </div>
          </div>
          <Link href={reportsHref} className="inline-flex min-h-11 shrink-0 items-center gap-1 rounded-xl px-2.5 text-sm font-semibold text-primary hover:bg-primary/10">{t('nav.reports')} <ArrowRight size={15} aria-hidden="true" /></Link>
        </div>
        {!comparison?.available || !comparison.delta ? (
          <div className="empty-hint flex flex-col items-center py-8"><KawaiiEmptyState variant="bento" size={88} className="mb-2" aria-hidden="true" /><p>{t('dashboard.comparison.unavailable')}</p></div>
        ) : comparison.drivers.length === 0 ? (
          <div className="empty-hint flex flex-col items-center py-8"><KawaiiEmptyState variant="cat" size={88} className="mb-2" aria-hidden="true" /><p>{t('dashboard.comparison.noChanges')}</p></div>
        ) : (
          <>
            <div className="mb-4 grid grid-cols-2 gap-3">
              <div className="rounded-2xl p-3" style={{ background: 'var(--surface-hover)' }}>
                <p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.comparison.previousNet')}</p>
                <strong className="mt-1 block tabular-nums" style={{ color: 'var(--text)' }}>{fmtMoney(comparison.previous?.net || 0, locale)}</strong>
              </div>
              <div className="rounded-2xl p-3" style={{ background: comparison.delta.net >= 0 ? 'var(--net-bg)' : 'var(--danger-bg)' }}>
                <p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.comparison.netChange')}</p>
                <strong className="mt-1 block tabular-nums" style={{ color: comparison.delta.net >= 0 ? 'var(--net)' : 'var(--danger)' }}>{comparison.delta.net >= 0 ? '+' : '−'}{fmtMoney(Math.abs(comparison.delta.net), locale)}</strong>
              </div>
            </div>
            <ol className="space-y-2">{comparison.drivers.map((driver, index) => {
              const improvesNet = driver.netContribution > 0;
              const Icon = improvesNet ? TrendingUp : TrendingDown;
              return (
                <li key={`${driver.type}-${driver.categoryId ?? driver.name}`}>
                  <Link href={comparison.window ? comparisonTransactionHref(
                    driver.type,
                    driver.categoryId,
                    driver.current === 0 && driver.previous > 0 ? comparison.window.previousStart : comparison.window.currentStart,
                    driver.current === 0 && driver.previous > 0 ? comparison.window.previousEnd : comparison.window.currentEnd
                  ) : '/finance/transactions'} className="group grid min-h-14 grid-cols-[2.5rem_minmax(0,1fr)] items-center gap-3 rounded-2xl border p-3 transition-colors hover:bg-primary/5 sm:grid-cols-[2.5rem_minmax(0,1fr)_auto]" style={{ borderColor: 'var(--border)' }}>
                    <span className="flex h-9 w-9 items-center justify-center rounded-xl text-xs font-bold" style={{ background: 'var(--surface-subtle)', color: 'var(--text-secondary)' }}>
                      <KawaiiCategoryIcon category={driver.name} type={driver.type} size={18} aria-hidden="true" />
                    </span>
                    <span className="min-w-0">
                      <span className="flex items-center gap-2"><span className="text-xs font-bold tabular-nums" style={{ color: 'var(--text-muted)' }}>#{index + 1}</span><span className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ background: driver.color }} /><span className="truncate text-sm font-semibold" style={{ color: 'var(--text)' }}>{driver.name}</span></span>
                      <span className="mt-0.5 flex items-center gap-1 text-xs" style={{ color: 'var(--text-muted)' }}><Icon size={13} aria-hidden="true" />{driver.isNew ? t('dashboard.comparison.newThisPeriod') : driver.delta > 0 ? t('dashboard.comparison.increased') : t('dashboard.comparison.decreased')}</span>
                    </span>
                    <strong className="col-start-2 text-end text-sm tabular-nums sm:col-start-auto" style={{ color: improvesNet ? 'var(--net)' : 'var(--danger)' }}>{driver.delta >= 0 ? '+' : '−'}{fmtMoney(Math.abs(driver.delta), locale)}</strong>
                  </Link>
                </li>
              );
            })}</ol>
          </>
        )}
      </section>
    ),
    cashOutlook: (
      <section key="cashOutlook" className="section-card xl:col-span-2" aria-labelledby="dashboard-cash-outlook-title">
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
              <KawaiiCalendarSakuraIcon size={22} />
            </span>
            <div>
              <h2 id="dashboard-cash-outlook-title" className="section-card-title">{t('dashboard.cashOutlook.title')}</h2>
              <p className="mt-0.5 text-sm" style={{ color: 'var(--text-muted)' }}>
                {cashOutlook?.windowStart && cashOutlook.windowEnd
                  ? t('dashboard.cashOutlook.window', { start: fmtDate(cashOutlook.windowStart, locale), end: fmtDate(cashOutlook.windowEnd, locale) })
                  : t('dashboard.cashOutlook.subtitle')}
              </p>
            </div>
          </div>
          <KawaiiCoinBadge size={22} aria-hidden="true" />
        </div>

        {cashOutlook?.available ? (
          <div className="space-y-5">
            <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
              <div className="min-w-0 rounded-xl p-4" style={{ background: 'var(--surface-hover)' }}>
                <p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.cashOutlook.startingBalance')}</p>
                <strong className="mt-1 block break-all text-lg tabular-nums" style={{ color: 'var(--text)' }}>{fmtMoney(cashOutlook.startingBalance, locale)}</strong>
              </div>
              <div className="min-w-0 rounded-xl p-4" style={{ background: 'var(--surface-hover)' }}>
                <p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.cashOutlook.scheduledNet')}</p>
                <strong className="mt-1 block break-all text-lg tabular-nums" style={{ color: cashOutlook.scheduledIncome - cashOutlook.scheduledExpense >= 0 ? 'var(--net)' : 'var(--danger)' }}>
                  {cashOutlook.scheduledIncome - cashOutlook.scheduledExpense >= 0 ? '+' : '−'}{fmtMoney(Math.abs(cashOutlook.scheduledIncome - cashOutlook.scheduledExpense), locale)}
                </strong>
              </div>
              <div className="min-w-0 rounded-xl p-4" style={{ background: 'var(--surface-hover)' }}>
                <p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.cashOutlook.closingBalance')}</p>
                <strong className="mt-1 block break-all text-lg tabular-nums" style={{ color: cashOutlook.projectedClosingBalance >= 0 ? 'var(--text)' : 'var(--danger)' }}>{fmtMoney(cashOutlook.projectedClosingBalance, locale)}</strong>
              </div>
              <div className="min-w-0 rounded-xl p-4" style={{ background: cashOutlook.firstShortfallDate ? 'var(--danger-bg)' : 'var(--net-bg)' }}>
                <p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.cashOutlook.lowestBalance')}</p>
                <strong className="mt-1 block break-all text-lg tabular-nums" style={{ color: cashOutlook.lowestProjectedBalance >= 0 ? 'var(--net)' : 'var(--danger)' }}>{fmtMoney(cashOutlook.lowestProjectedBalance, locale)}</strong>
                {cashOutlook.lowestBalanceDate && <span className="mt-1 block text-xs" style={{ color: 'var(--text-secondary)' }}>{fmtDate(cashOutlook.lowestBalanceDate, locale)}</span>}
              </div>
            </div>

            <div className="flex flex-col gap-2 rounded-xl border p-4 sm:flex-row sm:items-center sm:justify-between" style={{ borderColor: 'var(--border)' }}>
              <span className="text-sm" style={{ color: 'var(--text-secondary)' }}>{t('dashboard.cashOutlook.flowSummary', { income: fmtMoney(cashOutlook.scheduledIncome, locale), expense: fmtMoney(cashOutlook.scheduledExpense, locale), count: cashOutlook.occurrenceCount })}</span>
              <Link href="/finance/recurring" className="inline-flex min-h-11 shrink-0 items-center gap-1 rounded-lg px-2 text-sm font-semibold text-primary hover:bg-primary/10">{t('nav.recurring')} <ArrowRight size={15} aria-hidden="true" /></Link>
            </div>

            {cashOutlook.firstShortfallDate && (
              <div className="flex flex-col gap-3 rounded-xl p-4 sm:flex-row sm:items-start" style={{ background: 'var(--danger-bg)' }} role="status">
                <ShieldAlert className="mt-0.5 shrink-0" size={20} style={{ color: 'var(--danger)' }} aria-hidden="true" />
                <div className="min-w-0 flex-1"><p className="font-semibold" style={{ color: 'var(--text)' }}>{t('dashboard.cashOutlook.shortfallTitle')}</p><p className="mt-1 text-sm" style={{ color: 'var(--text-secondary)' }}>{t('dashboard.cashOutlook.shortfallBody', { date: fmtDate(cashOutlook.firstShortfallDate, locale), amount: fmtMoney(Math.abs(cashOutlook.firstShortfallBalance || 0), locale) })}</p></div>
                <Link href={cashOutlookActionHref} className="inline-flex min-h-11 shrink-0 items-center justify-center gap-1 rounded-lg px-3 text-sm font-semibold text-primary hover:bg-primary/10">{cashOutlookActionHref === '/finance/accounts' ? t('nav.accounts') : t('nav.recurring')} <ArrowRight size={15} aria-hidden="true" /></Link>
              </div>
            )}

            <div>
              <div className="mb-3 flex items-center justify-between gap-3">
                <h3 className="text-sm font-semibold" style={{ color: 'var(--text)' }}>{t('dashboard.cashOutlook.upcoming')}</h3>
                <span className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.cashOutlook.showing', { shown: Math.min(5, cashOutlook.upcomingEvents.length), total: cashOutlook.occurrenceCount })}</span>
              </div>
              {cashOutlook.upcomingEvents.length === 0 ? (
                <div className="empty-hint py-6"><p>{t('dashboard.cashOutlook.noUpcoming')}</p></div>
              ) : <ol className="grid gap-2 lg:grid-cols-2">
                {cashOutlook.upcomingEvents.slice(0, 5).map(event => (
                  <li key={`${event.scheduleId}-${event.date}`} className="grid grid-cols-[auto_minmax(0,1fr)] gap-3 rounded-xl border p-3 sm:grid-cols-[auto_minmax(0,1fr)_auto]" style={{ borderColor: 'var(--border)' }}>
                    <time dateTime={event.date} className="rounded-lg px-2 py-1 text-xs font-semibold tabular-nums" style={{ background: 'var(--surface-hover)', color: 'var(--text-secondary)' }}>{fmtDate(event.date, locale)}</time>
                    <span className="min-w-0 truncate text-sm font-medium" style={{ color: 'var(--text)' }}>{event.note || (event.type === 'income' ? t('features.common.income') : t('features.common.expense'))}</span>
                    <strong className="col-start-2 text-end text-sm tabular-nums sm:col-start-auto" style={{ color: event.type === 'income' ? 'var(--income)' : 'var(--expense)' }}>{event.type === 'income' ? '+' : '−'}{fmtMoney(event.amount, locale)}</strong>
                  </li>
                ))}
              </ol>}
            </div>

            {cashOutlook.uncoveredScheduleCount > 0 && <Link href="/finance/recurring" className="flex min-h-11 items-center justify-between gap-3 rounded-xl p-3 text-sm hover:brightness-95" style={{ background: 'var(--primary-light-bg)', color: 'var(--text-secondary)' }}><span>{t('dashboard.cashOutlook.coverage', { included: cashOutlook.includedScheduleCount, total: cashOutlook.activeScheduleCount, uncovered: cashOutlook.uncoveredScheduleCount })}</span><ArrowRight size={16} className="shrink-0" aria-hidden="true" /></Link>}
            <p className="rounded-xl border border-dashed p-3 text-xs leading-relaxed" style={{ borderColor: 'var(--border)', color: 'var(--text-muted)' }}>{t('dashboard.cashOutlook.disclaimer')}</p>
          </div>
        ) : (
          <div className="empty-hint flex flex-col items-center py-8">
            <KawaiiEmptyState variant="pilot" size={96} className="mb-2" aria-hidden="true" />
            <p>{t(`dashboard.cashOutlook.${cashOutlook?.unavailableReason || 'noSchedules'}`)}</p>
            <Link href={cashOutlook?.unavailableReason === 'noBankAccounts' ? '/finance/accounts' : '/finance/recurring'} className="mt-3 inline-flex min-h-11 items-center gap-1 rounded-xl px-3 font-semibold text-primary hover:bg-primary/10">
              {cashOutlook?.unavailableReason === 'noBankAccounts' ? t('nav.accounts') : t('nav.recurring')} <ArrowRight size={15} aria-hidden="true" />
            </Link>
          </div>
        )}
      </section>
    ),
    savingsScenario: <SavingsScenario key="savingsScenario" />,
    goalReminders: (
      <section key="goalReminders" className="section-card" aria-labelledby="dashboard-goal-reminders-title">
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: goalReminders.length > 0 ? 'var(--expense-bg)' : 'var(--income-bg)' }} aria-hidden="true">
              {goalReminders.length > 0 ? <KawaiiGoalStarIcon size={22} /> : <KawaiiShieldCheckIcon size={22} />}
            </span>
            <div>
              <h2 id="dashboard-goal-reminders-title" className="section-card-title">{t('dashboard.goalReminders.title')}</h2>
              <p className="mt-0.5 text-sm" style={{ color: 'var(--text-muted)' }}>{t('dashboard.goalReminders.subtitle')}</p>
            </div>
          </div>
          <KawaiiSparkleIcon size={20} style={{ color: goalReminders.length > 0 ? 'var(--expense)' : 'var(--income)' }} aria-hidden="true" />
        </div>
        {goalReminders.length === 0 ? (
          <div className="flex min-h-36 flex-col items-center justify-center rounded-2xl border border-dashed px-4 py-6 text-center" style={{ borderColor: 'var(--border)' }}>
            <KawaiiEmptyState variant="cat" size={84} className="mb-2" aria-hidden="true" />
            <p className="text-sm font-semibold" style={{ color: 'var(--text)' }}>{t('dashboard.goalReminders.allOnTrack')}</p>
            <Link href="/finance/goals" className="mt-3 inline-flex min-h-11 items-center gap-1 rounded-xl px-3 font-semibold text-primary hover:bg-primary/10">
              {t('nav.goals')} <ArrowRight size={15} aria-hidden="true" />
            </Link>
          </div>
        ) : (
          <>
            <ul className="space-y-2">{goalReminders.map(reminder => (
              <li key={reminder.id}>
                <Link href="/finance/goals" className="group flex min-h-14 items-center gap-3 rounded-2xl border px-3 py-2.5 transition-colors hover:bg-primary/5" style={{ borderColor: 'var(--border)' }}>
                  <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)', color: 'var(--expense)' }}><KawaiiGoalStarIcon size={20} aria-hidden="true" /></span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-semibold" style={{ color: 'var(--text)' }}>{reminder.name}</span>
                    <span className="mt-0.5 block text-xs tabular-nums" style={{ color: 'var(--text-muted)' }}>
                      {reminder.overdue
                        ? t('dashboard.goalReminders.overdue', { percent: reminder.progressPercent.toFixed(1), amount: fmtMoney(reminder.shortfallAmount, locale), date: fmtDate(reminder.targetDate, locale) })
                        : t('dashboard.goalReminders.behind', { percent: reminder.progressPercent.toFixed(1), amount: fmtMoney(reminder.shortfallAmount, locale), days: reminder.daysRemaining })}
                    </span>
                  </span>
                  <ArrowRight size={17} className="shrink-0 transition-transform group-hover:translate-x-1" style={{ color: 'var(--text-muted)' }} aria-hidden="true" />
                </Link>
              </li>
            ))}</ul>
            <Link href="/finance/goals" className="mt-3 inline-flex min-h-11 items-center gap-1 rounded-xl px-3 font-semibold text-primary hover:bg-primary/10">
              {t('dashboard.goalReminders.manage')} <ArrowRight size={15} aria-hidden="true" />
            </Link>
          </>
        )}
      </section>
    ),
    spending: (
      <section key="spending" className="section-card" aria-labelledby="dashboard-expense-title">
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)' }} aria-hidden="true">
              <KawaiiExpenseBerryIcon size={22} />
            </span>
            <div><h2 id="dashboard-expense-title" className="section-card-title">{t('dashboard.sections.expenseCategories')}</h2><p className="mt-0.5 text-sm tabular-nums" style={{ color: 'var(--text-muted)' }}>{fmtMoney(totalExpense, locale)}</p></div>
          </div>
          <Link href={reportsHref} className="inline-flex min-h-11 shrink-0 items-center gap-1 rounded-xl px-2.5 text-sm font-semibold text-primary hover:bg-primary/10">{t('nav.reports')} <ArrowRight size={15} aria-hidden="true" /></Link>
        </div>
        {expenseGroups.length === 0 ? (
          <div className="empty-hint flex flex-col items-center"><KawaiiEmptyState variant="bento" size={88} className="mb-2" aria-hidden="true" /><p>{t('dashboard.empty.noExpense')}</p></div>
        ) : (
          <div className="space-y-5">{expenseGroups.map((group: any) => (
            <div key={group.parentId}>
              <div className="mb-2 flex items-center justify-between gap-4 text-sm">
                <span className="flex min-w-0 items-center gap-2">
                  <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-xl" style={{ background: 'var(--expense-bg)' }} aria-hidden="true">
                    <KawaiiCategoryIcon category={group.parentName} type="expense" size={16} />
                  </span>
                  <span className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ background: group.parentColor }} />
                  <span className="truncate font-semibold" style={{ color: 'var(--text)' }}>{group.parentName}</span>
                </span>
                <span className="flex shrink-0 items-baseline gap-2"><span className="font-semibold tabular-nums" style={{ color: 'var(--text)' }}>{fmtMoney(group.total, locale)}</span><span className="text-xs tabular-nums" style={{ color: 'var(--text-muted)' }}>{percentLabel(totalExpense, group.total)}</span></span>
              </div>
              <div className="progress-track" style={{ height: 8 }} aria-hidden="true">
                <div className="progress-fill" style={{
                  '--progress-percent': `${percentOf(totalExpense, group.total)}%`,
                  background: group.parentColor,
                } as CSSProperties} />
              </div>
            </div>
          ))}</div>
        )}
      </section>
    ),
    portfolioHealth: (
      <section key="portfolioHealth" className="section-card" aria-labelledby="dashboard-portfolio-health-title">
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--income-bg)' }} aria-hidden="true">
              <KawaiiStockSproutIcon size={22} />
            </span>
            <div><h2 id="dashboard-portfolio-health-title" className="section-card-title">{t('dashboard.portfolioHealth.title')}</h2><p className="mt-0.5 text-sm" style={{ color: 'var(--text-muted)' }}>{t('dashboard.portfolioHealth.subtitle')}</p></div>
          </div>
          <KawaiiSparkleIcon size={20} style={{ color: 'var(--primary)' }} aria-hidden="true" />
        </div>
        {portfolio?.available ? (
          <div className="space-y-4">
            <div className="grid grid-cols-2 gap-3">
              <div className="rounded-2xl p-3" style={{ background: 'var(--surface-hover)' }}><p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.portfolioHealth.marketValue')}</p><strong className="mt-1 block tabular-nums" style={{ color: 'var(--text)' }}>{fmtMoney(portfolio.marketValue, locale, portfolio.currency || 'TWD')}</strong></div>
              <div className="rounded-2xl p-3" style={{ background: 'var(--surface-hover)' }}><p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.portfolioHealth.cost')}</p><strong className="mt-1 block tabular-nums" style={{ color: 'var(--text)' }}>{fmtMoney(portfolio.totalCost, locale, portfolio.currency || 'TWD')}</strong></div>
            </div>
            <div className="rounded-2xl border p-4" style={{ borderColor: 'var(--border)' }}>
              <div className="flex flex-wrap items-end justify-between gap-3">
                <div><p className="text-xs" style={{ color: 'var(--text-muted)' }}>{t('dashboard.portfolioHealth.unrealizedGross')}</p><strong className="mt-1 block text-xl tabular-nums" style={{ color: portfolio.unrealizedGrossPL >= 0 ? 'var(--pl-gain)' : 'var(--pl-loss)' }}>{portfolio.unrealizedGrossPL >= 0 ? '+' : '−'}{fmtMoney(Math.abs(portfolio.unrealizedGrossPL), locale, portfolio.currency || 'TWD')}</strong></div>
                <strong className="text-lg tabular-nums" style={{ color: portfolio.unrealizedGrossPL >= 0 ? 'var(--pl-gain)' : 'var(--pl-loss)' }}>{portfolio.costReturnRate == null ? '—' : `${portfolio.costReturnRate >= 0 ? '+' : ''}${portfolio.costReturnRate}%`}</strong>
              </div>
            </div>
            {portfolio.largestHolding && <p className="text-sm" style={{ color: 'var(--text-secondary)' }}>{t('dashboard.portfolioHealth.largestHolding', { name: portfolio.largestHolding.name, share: portfolio.largestHolding.share })}</p>}
            {portfolio.pricedHoldingCount < portfolio.holdingCount && <p className="rounded-xl p-3 text-sm" style={{ background: 'var(--danger-bg)', color: 'var(--text-secondary)' }}>{t('dashboard.portfolioHealth.coverage', { priced: portfolio.pricedHoldingCount, total: portfolio.holdingCount })}</p>}
            <p className="rounded-xl border border-dashed p-3 text-xs leading-relaxed" style={{ borderColor: 'var(--border)', color: 'var(--text-muted)' }}>{t('dashboard.portfolioHealth.disclaimer')}</p>
          </div>
        ) : (
          <div className="empty-hint flex flex-col items-center py-8">
            <KawaiiEmptyState variant="pilot" size={92} className="mb-2" aria-hidden="true" />
            <p>{t(`dashboard.portfolioHealth.${portfolio?.unavailableReason || 'noHoldings'}`)}</p>
            <Link href="/stocks/portfolio" className="mt-3 inline-flex min-h-11 items-center gap-1 rounded-xl px-3 font-semibold text-primary hover:bg-primary/10">{t('nav.stocksPortfolio')} <ArrowRight size={15} aria-hidden="true" /></Link>
          </div>
        )}
      </section>
    ),
    incomeRecent: (
      <div key="incomeRecent" className="section-card">
          <div className="section-card-header">
            <div className="flex items-center gap-3">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--income-bg)' }} aria-hidden="true">
                <KawaiiIncomeLeafIcon size={22} />
              </span>
              <h2 className="section-card-title">{t('dashboard.sections.incomeCategories')}</h2>
            </div>
            <span className="section-card-sub tabular-nums">{fmtMoney(totalIncome, locale)}</span>
          </div>
          {incomeRows.length === 0 ? <div className="empty-hint flex flex-col items-center py-8"><KawaiiEmptyState variant="bento" size={88} className="mb-2" aria-hidden="true" /><p>{t('dashboard.empty.noIncome')}</p></div> : (
            <div className="space-y-4">{incomeRows.map((row: any, index: number) => (
              <div key={`${row.parentId}-${row.categoryId ?? index}`}>
                <div className="mb-2 flex items-center justify-between gap-4 text-sm">
                  <span className="flex min-w-0 items-center gap-2 font-medium" style={{ color: 'var(--text)' }}>
                    <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-xl" style={{ background: 'var(--income-bg)' }} aria-hidden="true">
                      <KawaiiCategoryIcon category={row.name || row.parentName} type="income" size={16} />
                    </span>
                    <span className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ background: row.color || row.parentColor || 'var(--text-muted)' }} />
                    <span className="truncate">{row.parentName && row.parentName !== row.name ? `${row.parentName} › ` : ''}{row.name}</span>
                  </span>
                  <span className="shrink-0 font-semibold tabular-nums" style={{ color: 'var(--text)' }}>{fmtMoney(row.total, locale)}</span>
                </div>
                <div className="progress-track" aria-hidden="true">
                  <div className="progress-fill" style={{
                    '--progress-percent': `${percentOf(totalIncome, Number(row.total) || 0)}%`,
                    background: row.color || row.parentColor || 'var(--text-muted)',
                  } as CSSProperties} />
                </div>
              </div>
            ))}</div>
          )}
        </div>
    ),
  };

  const recentTransactions = (
    <section className="section-card" aria-labelledby="dashboard-recent-title">
          <div className="section-card-header">
            <div className="flex items-center gap-3">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
                <KawaiiLedgerBookIcon size={22} />
              </span>
              <div>
                <h2 id="dashboard-recent-title" className="section-card-title">{t('dashboard.sections.recentTransactions')}</h2>
                <p className="mt-0.5 text-sm" style={{ color: 'var(--text-muted)' }}>{t('dashboard.sections.recentCount', { count: recentRows.length })}</p>
              </div>
            </div>
            <Link href="/finance/transactions" className="inline-flex min-h-11 shrink-0 items-center gap-1 rounded-xl px-2.5 text-sm font-semibold text-primary hover:bg-primary/10">{t('ux.viewAllTransactions')} <ArrowRight size={15} aria-hidden="true" /></Link>
          </div>
          {recentRows.length === 0 ? <div className="empty-hint flex flex-col items-center py-8"><KawaiiEmptyState variant="bento" size={100} className="mb-2" aria-hidden="true" /><p>{t('dashboard.empty.noTransactions')}</p></div> : (
            <ul className="space-y-2">{recentRows.map((row: any) => (
              <li key={row.id} className="flex flex-wrap items-center gap-3 rounded-2xl border p-3 transition-colors hover:bg-primary/5 sm:flex-nowrap" style={{ borderColor: 'var(--border)' }}>
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl" style={{ background: row.type === 'income' ? 'var(--income-bg)' : 'var(--expense-bg)', color: row.type === 'income' ? 'var(--income)' : 'var(--expense)' }} aria-hidden="true">
                  <KawaiiCategoryIcon category={row.cat_name} type={row.type} size={22} />
                </span>
                <span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold" style={{ color: 'var(--text)' }}>{row.cat_name || t('dashboard.uncategorized')}</span><span className="block text-xs tabular-nums" style={{ color: 'var(--text-muted)' }}>{row.date}</span>{row.note && <span className="block truncate text-xs" style={{ color: 'var(--text-secondary)' }}>{row.note}</span>}</span>
                <span className="w-full text-end text-sm font-bold tabular-nums sm:w-auto sm:shrink-0" style={{ color: row.type === 'income' ? 'var(--income)' : 'var(--expense)' }}>{row.type === 'income' ? '+' : '−'}{fmtMoney(row.amount, locale)}</span>
              </li>
            ))}</ul>
          )}
        </section>
  );

  const visibleModules = layout.moduleOrder.filter(id => !layout.hiddenModules.includes(id));

  return (
    <AppLayout user={user}>
      <div className="dashboard-page mx-auto w-full max-w-[1600px] space-y-6 md:space-y-8">
        <header className="dashboard-page-header">
          <div className="page-header flex-row items-center gap-3">
            <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl border shadow-xs" style={{ background: 'var(--primary-light-bg)', borderColor: 'var(--border)' }} aria-hidden="true">
              <KawaiiPilotMascot size={40} />
            </span>
            <div>
              <h1>{t('dashboard.title')}</h1>
            </div>
          </div>
          <div className="flex justify-end"><DashboardRecordLink /></div>
          <div className="dashboard-period"><DashboardFilters /></div>
        </header>

        <div className="space-y-3">
          <section className="dashboard-hero relative overflow-hidden rounded-[24px] p-5 text-white shadow-lg sm:p-7 lg:p-8" aria-labelledby="dashboard-overview-title">
            <div className="dashboard-hero-gridline pointer-events-none absolute inset-0" aria-hidden="true" />
            <div className="dashboard-hero-mark pointer-events-none absolute -right-10 -top-14 h-64 w-64 rounded-full" aria-hidden="true" />
            <div className="pointer-events-none absolute right-6 top-4 hidden opacity-20 lg:block" aria-hidden="true">
              <KawaiiPilotMascot size={88} />
            </div>
            <div className="relative grid gap-4 sm:gap-7 lg:grid-cols-[1.05fr_0.95fr] lg:items-end">
              <div className="min-w-0">
                <p id="dashboard-overview-title" className="dashboard-hero-label flex items-center gap-2 text-sm font-medium text-white/95">
                  <KawaiiNetCrownIcon size={18} aria-hidden="true" />
                  <span>{t('dashboard.kpi.net')}</span>
                </p>
                <h2 className="dashboard-hero-value mt-1 wrap-anywhere text-3xl font-extrabold tracking-[-0.04em] text-white tabular-nums sm:text-5xl lg:text-6xl">{fmtMoney(net, locale)}</h2>
                <p className="mt-3 inline-flex items-center gap-2 rounded-full border border-white/20 bg-white/12 px-3 py-1 text-xs font-semibold text-white/95 sm:text-sm">
                  <KawaiiCalendarSakuraIcon size={16} aria-hidden="true" />
                  <span>{dashboardMonth}</span>
                  <KawaiiSparkleIcon size={14} aria-hidden="true" />
                </p>
              </div>
              <div className="dashboard-totals gap-2 sm:gap-3">
                {[
                  { label: t('dashboard.overview.income'), value: fmtMoney(totalIncome, locale), href: transactionHref(data.yearMonth, 'income'), Icon: KawaiiIncomeLeafIcon },
                  { label: t('dashboard.overview.expense'), value: fmtMoney(totalExpense, locale), href: transactionHref(data.yearMonth, 'expense'), Icon: KawaiiExpenseBerryIcon },
                  comparison?.available && comparison.delta
                    ? { label: t('dashboard.comparison.netChange'), value: `${comparison.delta.net >= 0 ? '+' : '−'}${fmtMoney(Math.abs(comparison.delta.net), locale)}`, href: reportsHref, Icon: KawaiiNetCrownIcon }
                    : { label: t('dashboard.kpi.bankAccounts'), value: fmtMoney(data.bankBalance, locale), href: '/finance/accounts', Icon: KawaiiBankBuildingIcon },
                ].map(({ label, value, href, Icon }) => (
                  <Link key={label} href={href} className="group min-w-0 rounded-2xl border border-white/15 bg-white/12 p-3 transition-colors hover:bg-white/20 sm:p-4">
                    <span className="flex items-center justify-between gap-2 text-xs font-medium text-white/95">
                      <span className="flex min-w-0 items-center gap-1.5">
                        <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-lg bg-white/20" aria-hidden="true">
                          <Icon size={15} />
                        </span>
                        <span className="truncate">{label}</span>
                      </span>
                      <ArrowUpRight size={15} className="shrink-0" aria-hidden="true" />
                    </span>
                    <strong className="mt-2 block wrap-anywhere text-base font-bold text-white tabular-nums">{value}</strong>
                  </Link>
                ))}
              </div>
            </div>
          </section>

          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex flex-wrap items-center gap-2">
              {quickActions.map(({ href, label, icon: Icon, surface }) => (
                <Link
                  key={href}
                  href={href}
                  className="inline-flex min-h-10 items-center gap-2 rounded-2xl border px-3 py-1.5 text-xs font-semibold transition-transform hover:-translate-y-0.5 sm:text-sm"
                  style={{ background: 'var(--surface)', borderColor: 'var(--border)', color: 'var(--text)' }}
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

        {!layout.hiddenModules.includes('incomeRecent') && recentTransactions}

        <Disclosure title={t('ux.dashboardDetails')}>
          <div className="mb-4 flex flex-wrap justify-between gap-2">
            <p className="self-center text-sm text-[var(--text-secondary)]">{t('dashboard.dataStatus.queriedAt', { time: generatedAtLabel })}</p>
            <DashboardPersonalization initialLayout={layout} updatedAt={data.preferences?.updatedAt || 0} />
          </div>
          <div className="dashboard-module-grid grid gap-6 xl:grid-cols-2">
            {visibleModules.map(id => modules[id])}
          </div>
        </Disclosure>
      </div>
    </AppLayout>
  );
}
