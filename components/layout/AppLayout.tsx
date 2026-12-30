'use client';

import dynamic from 'next/dynamic';
import { usePathname } from 'next/navigation';
import { Suspense, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { ApiResponseError } from '@/lib/clientApi';
import { shellLanded } from '@/lib/motion';
import { ActiveLedgerProvider, useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import OfflineSyncStatus from '@/components/features/offline/OfflineSyncStatus';
import UnsentSheet from '@/components/features/offline/UnsentSheet';
import PwaRegistrar from '@/components/features/pwa/PwaRegistrar';
import { useT } from '@/components/i18n/I18nProvider';
import { CurrentUserProvider, useCurrentUser } from './CurrentUserProvider';
import MobileNav from './MobileNav';
import { FallbackHeader } from './PageHeader';
import QuickAddHost from './QuickAddHost';
import QuickNavEditor from './QuickNavEditor';
import ReadOnlyDialog from './ReadOnlyDialog';
import { useRouteMotion } from './routeMotion';
import SearchPanel from './SearchPanel';
import { ShellProvider, useIsDark, useShell } from './ShellContext';
import Sidebar from './Sidebar';
import TopNav from './TopNav';
import './shell.css';

/**
 * 還沒改用 PageHeader 的頁面，補一個只給報讀軟體的 <h1>。
 * 頁面改版時不必來這裡刪：宣告 PageHeader 之後這一份會自動藏起來。
 */
const LEGACY_HEADINGS: Record<string, string> = {
  '/finance/transactions': 'nav.transactions',
  '/finance/calendar': 'nav.calendar',
  '/finance/reports': 'nav.reports',
  '/finance/budget': 'nav.budget',
  '/finance/goals': 'nav.goals',
  '/finance/accounts': 'nav.accounts',
  '/finance/categories': 'nav.categories',
  '/finance/tags': 'nav.tags',
  '/finance/recurring': 'nav.recurring',
  '/stocks/portfolio': 'nav.stocksPortfolio',
  '/stocks/transactions': 'nav.titleStockTransactions',
  '/stocks/dividends': 'nav.titleStockDividends',
  '/stocks/realized': 'nav.titleStockRealized',
  '/stocks/performance': 'features.stocks.tabs.performance',
  '/stocks/settings': 'nav.titleStockSettings',
  '/settings/account': 'nav.account',
  '/settings/admin': 'nav.admin',
  '/settings/mcp': 'nav.mcp',
  '/settings/mcp-connections': 'nav.mcpConnections',
  '/settings/api-integration': 'nav.apiIntegration',
  '/settings/notifications': 'nav.notifications',
};

export default function AppLayout({ children }: { children: React.ReactNode }) {
  return (
    <CurrentUserProvider>
      <ActiveLedgerProvider>
        <ShellProvider>
          <AppShell>{children}</AppShell>
        </ShellProvider>
      </ActiveLedgerProvider>
    </CurrentUserProvider>
  );
}

/** 教學有課文和動畫，打開才下載，其他頁面不必等它。 */
const GuideDialog = dynamic(() => import('@/components/features/guide/Guide').then(file => file.GuideDialog), { ssr: false });

/** 往下捲之後，頂欄換成有底色的樣子。直接改屬性，捲動時不必重畫 React。 */
function useScrolled() {
  const column = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const mark = () => column.current?.toggleAttribute('data-scrolled', window.scrollY > 4);
    mark();
    window.addEventListener('scroll', mark, { passive: true });
    return () => window.removeEventListener('scroll', mark);
  }, []);
  return column;
}

/** 手機打開鍵盤時收起底部導覽，並記下看得到的高度給搜尋面板用。 */
function useKeyboardInset() {
  useEffect(() => {
    const view = window.visualViewport;
    if (!view) return;
    const root = document.documentElement;
    const update = () => {
      // 兩指放大也會讓可視範圍變小，要先除掉。
      const height = view.height * view.scale;
      const typing = document.activeElement?.matches('input, textarea, select, [contenteditable="true"]') === true;
      root.toggleAttribute('data-keyboard', typing && window.innerHeight - height > 150);
      root.style.setProperty('--shell-view', `${Math.round(height)}px`);
    };
    update();
    view.addEventListener('resize', update);
    return () => {
      view.removeEventListener('resize', update);
      root.removeAttribute('data-keyboard');
      root.style.removeProperty('--shell-view');
    };
  }, []);
}

let focusKey: string | null = null;

/** 分頁列跟著每一頁重新畫，按了以後鍵盤焦點會掉回頁首。記住剛才按的是哪一個連結，換頁後放回去。 */
function useKeepFocus(pathname: string) {
  useEffect(() => {
    if (!focusKey || document.activeElement !== document.body) return;
    const targets = document.querySelectorAll<HTMLElement>(`[data-focus-key="${CSS.escape(focusKey)}"]`);
    [...targets].find(node => node.offsetParent !== null)?.focus({ preventScroll: true });
  }, [pathname]);
  useEffect(() => {
    const remember = (event: FocusEvent) => {
      focusKey = (event.target as HTMLElement | null)?.closest<HTMLElement>('[data-focus-key]')?.dataset.focusKey ?? null;
    };
    document.addEventListener('focusin', remember);
    return () => document.removeEventListener('focusin', remember);
  }, []);
}

function AppShell({ children }: { children: React.ReactNode }) {
  const { user, error: userError, retry: retryUser } = useCurrentUser();
  const { error: ledgerError } = useActiveLedger();
  const { sky, panel, setPanel } = useShell();
  const sessionExpired = [userError, ledgerError].find(error => error instanceof ApiResponseError && error.status === 401);
  const pathname = usePathname();
  const { t } = useT();
  const dark = useIsDark();
  const column = useScrolled();
  const main = useRouteMotion(pathname);
  useKeyboardInset();
  useLayoutEffect(shellLanded, []);
  useKeepFocus(pathname);
  const close = () => setPanel(null);
  // 打開過就留著，關閉時才有淡出，再打開也不必重新下載。
  const [guide, setGuide] = useState(false);
  if (panel === 'guide' && !guide) setGuide(true);

  // 綁定目前登入使用者由 OfflineSyncStatus 在啟動同步前完成，避免 child effect
  // 先於此 layout effect 執行、使舊佇列以未綁定使用者的 key 開始同步。
  return (
    <div className="shell">
      <a href="#main-content" className="shell-skip">{t('shell.skipToContent')}</a>
      <Sidebar />
      {/* 首頁會在程式載入前先填上 data-sky，第一眼就是對的天空。 */}
      <div ref={column} className="shell-col" suppressHydrationWarning data-sky={sky ? (dark ? 'night' : sky) : undefined}>
        <TopNav />
        <main ref={main} id="main-content" tabIndex={-1} className="shell-main">
          <FallbackHeader heading={LEGACY_HEADINGS[pathname] ? t(LEGACY_HEADINGS[pathname]) : null} />
          {sessionExpired ? <LoadErrorState error={sessionExpired} onRetry={retryUser} /> : children}
        </main>
        <MobileNav />
        <div className="shell-floats">
          <OfflineSyncStatus userId={user?.id ?? null} />
          <PwaRegistrar />
        </div>
      </div>
      {guide && <GuideDialog />}
      <SearchPanel open={panel === 'search'} onClose={close} />
      <Suspense fallback={null}><QuickAddHost /></Suspense>
      <ReadOnlyDialog open={panel === 'readOnly'} onClose={close} />
      <UnsentSheet open={panel === 'unsent'} onClose={close} />
      <QuickNavEditor open={panel === 'quickNav'} onClose={close} />
    </div>
  );
}
