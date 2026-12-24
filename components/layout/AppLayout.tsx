'use client';

import Link from 'next/link';
import { ChevronLeft } from 'lucide-react';
import { usePathname } from 'next/navigation';
import { KawaiiGridBentoIcon } from '@/components/icons/KawaiiIcons';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { ApiResponseError } from '@/lib/clientApi';
import { CurrentUserProvider, useCurrentUser } from './CurrentUserProvider';
import Sidebar from './Sidebar';
import TopNav from './TopNav';
import MobileNav from './MobileNav';
import { activeMainSection } from './navigation';
import { ActiveLedgerProvider, useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import OfflineSyncStatus from '@/components/features/offline/OfflineSyncStatus';
import PwaRegistrar from '@/components/features/pwa/PwaRegistrar';
import { useT } from '@/components/i18n/I18nProvider';
import { useMainNavigation } from './useMainNavigation';

// 頁首標題對應的譯文鍵，於 render 時用 t() 解析。
const PAGE_TITLE_KEYS: Record<string, string> = {
  '/more': 'mobileLegacy.more',
  '/stocks/performance': 'features.stocks.tabs.performance',
  '/dashboard':            'nav.dashboard',
  '/finance/info-board':   'nav.infoBoard',
  '/finance/transactions': 'nav.transactions',
  '/finance/calendar':     'nav.calendar',
  '/finance/reports':      'nav.reports',
  '/finance/budget':       'nav.budget',
  '/finance/goals':        'nav.goals',
  '/finance/accounts':     'nav.accounts',
  '/finance/categories':   'nav.categories',
  '/finance/tags':         'nav.tags',
  '/finance/recurring':    'nav.recurring',
  '/finance/invoices':     'nav.invoices',
  '/finance/reconciliation': 'nav.reconciliation',
  '/stocks':               'nav.titleStocks',
  '/stocks/portfolio':     'nav.stocksPortfolio',
  '/stocks/transactions':  'nav.titleStockTransactions',
  '/stocks/dividends':     'nav.titleStockDividends',
  '/stocks/realized':      'nav.titleStockRealized',
  '/stocks/settings':      'nav.titleStockSettings',
  '/api-credits':          'nav.titleApiCredits',
  '/settings/account':     'nav.account',
  '/settings/admin':       'nav.admin',
  '/settings/export':      'nav.exportImport',
  '/settings/ledgers':       'nav.ledgers',
  '/settings/mcp':           'nav.mcp',
  '/settings/mcp-connections': 'nav.mcpConnections',
  '/settings/api-integration': 'nav.apiIntegration',
  '/settings/notifications':   'nav.notifications',
};

export default function AppLayout({ children }: { children: React.ReactNode }) {
  return (
    <CurrentUserProvider>
      <ActiveLedgerProvider>
        <AppShell>{children}</AppShell>
      </ActiveLedgerProvider>
    </CurrentUserProvider>
  );
}

/** 身分或帳本清單讀取失敗時，說明哪些功能暫停並提供重試。頁面其他內容照常顯示。 */
function ShellNotice({ message, onRetry }: { message: string; onRetry: () => void }) {
  const { t } = useT();
  return (
    <div role="alert" className="mb-4 flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-[var(--warning-border)] bg-[var(--warning-bg)] px-4 py-2 text-sm text-[var(--text)]">
      <span className="min-w-0 flex-1">{message}</span>
      <Button type="button" variant="outline" size="sm" onClick={onRetry}>{t('asyncState.retry')}</Button>
    </div>
  );
}

function AppShell({ children }: { children: React.ReactNode }) {
  const { user, error: userError, retry: retryUser } = useCurrentUser();
  const { readOnly, error: ledgerError, retry: retryLedgers } = useActiveLedger();
  const { ids } = useMainNavigation();
  const sessionExpired = [userError, ledgerError].find(error => error instanceof ApiResponseError && error.status === 401);
  const pathname = usePathname();
  const { t } = useT();
  const titleKey = PAGE_TITLE_KEYS[pathname];
  const isLedgerView = pathname === '/dashboard' || pathname === '/more'
    || pathname.startsWith('/finance/') || pathname.startsWith('/stocks/')
    || pathname === '/settings/ledgers';
  const title = titleKey ? t(titleKey) : 'AssetPilot';
  const contentProvidesHeading = pathname === '/dashboard'
    || pathname === '/more'
    || pathname === '/finance/info-board'
    || pathname === '/settings/export'
    || pathname === '/settings/ledgers'
    // 對帳頁面自行渲染 <h1>（標題層級由頁面內容決定），避免與 layout 的標題重複。
    || pathname === '/finance/invoices'
    || pathname === '/finance/reconciliation';

  // 綁定目前登入使用者由 OfflineSyncStatus 在啟動同步前完成，避免 child effect
  // 先於此 layout effect 執行、使舊佇列以未綁定使用者的 key 開始同步。
  return (
    <div className="flex min-h-dvh" style={{ background: 'var(--app-bg)' }}>
      <a
        href="#main-content"
        className="fixed start-4 top-4 z-[100] -translate-y-24 rounded-full bg-[var(--primary-solid)] px-4 py-2 font-semibold text-white shadow-lg transition-transform focus:translate-y-0"
      >
        {t('shell.skipToContent')}
      </a>
      <Sidebar />
      <div className="flex min-w-0 flex-1 flex-col">
        <TopNav pageTitle={title} />
        <main id="main-content" tabIndex={-1} className="app-main w-full max-w-[1560px] flex-1 p-4 pb-[calc(6rem+env(safe-area-inset-bottom))] md:p-6 md:pb-[calc(6rem+env(safe-area-inset-bottom))] lg:p-8">
          {activeMainSection(pathname, ids) === 'more'
            && pathname !== '/more'
            && pathname !== '/finance/transactions' && (
            <Link
              href="/more"
              className="mb-4 inline-flex min-h-10 items-center gap-1.5 rounded-full border border-[var(--border)] bg-[var(--surface)] px-3.5 py-1.5 text-sm font-semibold text-[var(--primary-solid)] shadow-xs transition-colors hover:bg-[var(--primary-light-bg)] dark:text-[var(--primary)]"
            >
              <ChevronLeft size={16} aria-hidden="true" className="rtl:rotate-180" />
              <KawaiiGridBentoIcon size={16} aria-hidden="true" />
              <span>{t('mobileLegacy.more')}</span>
            </Link>
          )}
          {readOnly && isLedgerView && (
            <p className="mb-4 rounded-2xl border border-[var(--border)] bg-[var(--surface-subtle)] p-3.5 text-sm text-[var(--text-secondary)]">
              {t('ledger.readOnlyNotice')}
            </p>
          )}
          {!contentProvidesHeading && <h1 className="sr-only">{title}</h1>}
          {sessionExpired ? <LoadErrorState error={sessionExpired} onRetry={retryUser} /> : (
            <>
              {!!userError && <ShellNotice message={t('asyncState.identityFailed')} onRetry={retryUser} />}
              {/* 帳本管理頁自己會顯示清單的讀取失敗。 */}
              {!!ledgerError && pathname !== '/settings/ledgers' && <ShellNotice message={t('asyncState.ledgersFailed')} onRetry={retryLedgers} />}
              {children}
            </>
          )}
        </main>
      </div>
      <MobileNav />
      <OfflineSyncStatus userId={user?.id ?? null} />
      <PwaRegistrar />
    </div>
  );
}
