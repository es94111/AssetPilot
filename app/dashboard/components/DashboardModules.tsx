import type { CSSProperties, ReactNode } from 'react';
import Link from 'next/link';
import {
  ArrowRight,
  ArrowUpRight,
  Clock3,
  ShieldAlert,
} from 'lucide-react';
import {
  KawaiiBankBuildingIcon,
  KawaiiBellIcon,
  KawaiiCategoryIcon,
  KawaiiEmptyState,
  KawaiiExpenseBerryIcon,
  KawaiiGoalStarIcon,
  KawaiiIncomeLeafIcon,
  KawaiiLedgerBookIcon,
  KawaiiNetCrownIcon,
  KawaiiPilotMascot,
  KawaiiRecurringLoopIcon,
  KawaiiShieldCheckIcon,
  KawaiiSparkleIcon,
  KawaiiStockSproutIcon,
  KawaiiTagRibbonIcon,
} from '@/components/icons/KawaiiIcons';
import type { DashboardResponse } from '@/lib/dashboardHelpers';
import type { DashboardModuleId } from '@/lib/dashboardPreferences';
import { formatLedgerAmount as fmtMoney, formatLedgerEntry } from '@/lib/formatLedgerAmount';
import { localeTag } from '@/lib/i18n/localeTag';
import type { TranslateFn } from '@/lib/i18n/translate';
import {
  fmtDate,
  percentOf,
  percentLabel,
  dashboardMonthRange,
  transactionHref,
  groupCategoryRows,
} from './dashboardFormat';
import { buildInsightModules } from './InsightModules';
import MonthlyExpenseHeatmap from './MonthlyExpenseHeatmap';
import { SavingsScenario } from './SavingsScenario';

/** 儀表板各區塊的內容。排列與顯示與否由 DashboardBody 依個人設定決定。 */
export function buildDashboardModules(data: DashboardResponse, locale: string, t: TranslateFn) {
  const layout = data.preferences.layout;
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
      href: transactionHref(data.yearMonth, { categoryId: '__uncategorized__' }),
    } : null,
    dataStatus.unpricedHoldingCount > 0 ? {
      key: 'unpriced', icon: KawaiiStockSproutIcon,
      label: t('dashboard.attention.unpriced', { count: dataStatus.unpricedHoldingCount }),
      href: '/stocks/portfolio',
    } : null,
  ].filter((item): item is NonNullable<typeof item> => item !== null);
  const firstAttention = !layout.hiddenModules.includes('attention') && attentionItems[0];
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

  const modules: Record<DashboardModuleId, ReactNode> = {
    summary: (
      <section className="dashboard-hero" aria-label={t('dashboard.personalize.modules.summary')}>
        <div className="min-w-0">
          <p className="dashboard-hero-label">
            <KawaiiNetCrownIcon size={18} aria-hidden="true" />{t('ux.periodBalance')}
            <KawaiiPilotMascot size={40} className="ms-auto shrink-0 opacity-80" aria-hidden="true" />
          </p>
          <h2 className="dashboard-hero-value">{fmtMoney(net, locale)}</h2>
          <p className="dashboard-hero-note">{t(recentRows.length === 0 ? 'ux.periodEmpty'
            : net > 0 ? 'ux.periodSurplus' : net < 0 ? 'ux.periodDeficit' : 'ux.periodEven')}</p>
        </div>
        <div className="dashboard-totals">
          {[
            { label: t('dashboard.overview.income'), value: totalIncome, type: 'income' as const, Icon: KawaiiIncomeLeafIcon },
            { label: t('dashboard.overview.expense'), value: totalExpense, type: 'expense' as const, Icon: KawaiiExpenseBerryIcon },
          ].map(({ label, value, type, Icon }) => (
            <Link key={type} href={transactionHref(data.yearMonth, { type })}>
              <span><Icon size={18} aria-hidden="true" />{label}<ArrowUpRight size={15} aria-hidden="true" /></span>
              <strong>{fmtMoney(value, locale)}</strong>
            </Link>
          ))}
        </div>
      </section>
    ),
    heatmap: <MonthlyExpenseHeatmap yearMonth={data.yearMonth} locale={locale} />,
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
    ...buildInsightModules(data, locale, t, { reportsHref, cashOutlookActionHref }),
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
      <section className="section-card" aria-label={t('dashboard.personalize.modules.spending')} aria-labelledby="dashboard-expense-title">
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
          <div className="space-y-2">{expenseGroups.map((group: any) => (
            <Link
              key={group.parentId}
              href={transactionHref(data.yearMonth, { type: 'expense', categoryId: String(group.filterId) })}
              data-category-id={group.filterId}
              className="block rounded-2xl p-3 transition-colors hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]"
            >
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
            </Link>
          ))}</div>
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
              <Link
                key={`${row.parentId}-${row.categoryId ?? index}`}
                href={transactionHref(data.yearMonth, {
                  type: 'income',
                  categoryId: String(row.categoryId || row.parentId || '__uncategorized__'),
                  exactCategory: Boolean(row.isOtherGroup && row.parentId && row.parentId !== '__uncategorized__'),
                })}
                className="block rounded-[var(--radius-sm)] p-2 transition-colors hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]"
              >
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
              </Link>
            ))}</div>
          )}
        </div>
    ),
    recent: (
      <section className="section-card" aria-label={t('dashboard.personalize.modules.recent')}>
        <div className="section-card-header">
          <div className="flex items-center gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
              <KawaiiLedgerBookIcon size={22} />
            </span>
            <div>
              <h2 className="section-card-title">{t('dashboard.sections.recentTransactions')}</h2>
              <p className="mt-0.5 text-sm" style={{ color: 'var(--text-muted)' }}>{t('dashboard.sections.recentCount', { count: recentRows.length })}</p>
            </div>
          </div>
          <Link href="/finance/transactions" className="inline-flex min-h-11 shrink-0 items-center gap-1 rounded-xl px-2.5 text-sm font-semibold text-primary hover:bg-primary/10">{t('ux.viewAllTransactions')} <ArrowRight size={15} aria-hidden="true" /></Link>
        </div>
        {recentRows.length === 0 ? <div className="empty-hint flex flex-col items-center py-8"><KawaiiEmptyState variant="bento" size={100} className="mb-2" aria-hidden="true" /><p>{t('dashboard.empty.noTransactions')}</p></div> : (
          <ul className="space-y-2">{recentRows.map((row: any) => {
            const incoming = row.type === 'income';
            const entry = formatLedgerEntry({
              amount: row.amount, originalAmount: row.original_amount, currency: row.currency, incoming, locale,
            });
            return (
              <li key={row.id} className="flex flex-wrap items-center gap-3 rounded-2xl border p-3 transition-colors hover:bg-primary/5 sm:flex-nowrap" style={{ borderColor: 'var(--border)' }}>
                <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl" style={{ background: row.type === 'income' ? 'var(--income-bg)' : 'var(--expense-bg)', color: row.type === 'income' ? 'var(--income)' : 'var(--expense)' }} aria-hidden="true">
                  <KawaiiCategoryIcon category={row.cat_name} type={row.type} size={22} />
                </span>
                <span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold" style={{ color: 'var(--text)' }}>{row.cat_name || t('dashboard.uncategorized')}</span><span className="block text-xs tabular-nums" style={{ color: 'var(--text-muted)' }}>{row.date}</span>{row.note && <span className="block truncate text-xs" style={{ color: 'var(--text-secondary)' }}>{row.note}</span>}</span>
                <span className="w-full text-end text-sm font-bold tabular-nums sm:w-auto sm:shrink-0" style={{ color: incoming ? 'var(--income)' : 'var(--expense)' }}>
                  {entry.amount}
                  {entry.original && <span className="block text-xs font-normal text-[var(--text-secondary)]">{entry.original}</span>}
                </span>
              </li>
            );
          })}</ul>
        )}
      </section>
    ),
  };

  return { modules, firstAttention, generatedAtLabel, reportsHref };
}
