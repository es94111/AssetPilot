import Link from 'next/link';
import {
  ArrowRight,
  ShieldAlert,
  TrendingDown,
  TrendingUp,
} from 'lucide-react';
import {
  KawaiiCalendarSakuraIcon,
  KawaiiCategoryIcon,
  KawaiiCoinBadge,
  KawaiiEmptyState,
  KawaiiReportPieIcon,
  KawaiiSparkleIcon,
  KawaiiStockSproutIcon,
} from '@/components/icons/KawaiiIcons';
import type { DashboardResponse } from '@/lib/dashboardHelpers';
import { formatLedgerAmount as fmtMoney } from '@/lib/formatLedgerAmount';
import type { TranslateFn } from '@/lib/i18n/translate';
import {
  fmtDate,
  comparisonTransactionHref,
} from './dashboardFormat';

/** 收支變化、現金流預估與投資概況。 */
export function buildInsightModules(
  data: DashboardResponse,
  locale: string,
  t: TranslateFn,
  { reportsHref, cashOutlookActionHref }: { reportsHref: string; cashOutlookActionHref: string },
) {
  const comparison = data.comparison;
  const portfolio = data.portfolioHealth;
  const cashOutlook = data.cashOutlook;

  return {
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
  };
}
