import type { QuickNavId } from '@/lib/navigationPreferences';

/**
 * 全站的導覽結構。側欄、頁內分頁、底部導覽、「更多」頁和搜尋面板都讀這一份。
 * 文字是譯文鍵（`ui.shell.*`），圖示在 navIcons.ts。
 */
export type SectionId = 'home' | 'transactions' | 'accounts' | 'invest' | 'planning' | 'analysis' | 'settings';

export type NavTab = {
  path: string;
  label: string;
  /** 不放進分頁列、但屬於這個分頁的其他頁面。 */
  also?: readonly string[];
  /** 只有這個網址本身才算，底下的頁面不算。 */
  exact?: boolean;
  /** 只有管理員看得到。真正的權限檢查在 API。 */
  admin?: boolean;
};

export type NavSection = {
  id: SectionId;
  path: string;
  label: string;
  /** 空的代表這一區只有一頁，不顯示分頁列。 */
  tabs: readonly NavTab[];
};

const tab = (path: string, label: string, extra: Partial<NavTab> = {}): NavTab => ({ path, label: `ui.shell.tabs.${label}`, ...extra });

export const SECTIONS: readonly NavSection[] = [
  { id: 'home', path: '/dashboard', label: 'ui.shell.nav.home', tabs: [] },
  { id: 'transactions', path: '/finance/transactions', label: 'ui.shell.nav.transactions', tabs: [
    tab('/finance/transactions', 'list'),
    tab('/finance/calendar', 'calendar'),
    tab('/finance/invoices', 'invoices'),
    tab('/finance/reconciliation', 'reconciliation'),
  ] },
  { id: 'accounts', path: '/finance/accounts', label: 'ui.shell.nav.accounts', tabs: [] },
  { id: 'invest', path: '/stocks/portfolio', label: 'ui.shell.nav.invest', tabs: [
    tab('/stocks/portfolio', 'holdings'),
    tab('/stocks/transactions', 'trades'),
    tab('/stocks/dividends', 'dividends'),
    tab('/stocks/realized', 'realized'),
    tab('/stocks/performance', 'performance'),
    tab('/stocks/settings', 'plans'),
  ] },
  { id: 'planning', path: '/finance/budget', label: 'ui.shell.nav.planning', tabs: [
    tab('/finance/budget', 'budget'),
    tab('/finance/goals', 'goals'),
    tab('/finance/recurring', 'recurring'),
  ] },
  { id: 'analysis', path: '/finance/reports', label: 'ui.shell.nav.analysis', tabs: [
    tab('/finance/reports', 'reports'),
    tab('/finance/info-board', 'yearly'),
  ] },
  { id: 'settings', path: '/settings', label: 'ui.shell.nav.settings', tabs: [
    tab('/settings', 'overview', { exact: true }),
    tab('/settings/account', 'account'),
    tab('/settings/notifications', 'notifications'),
    tab('/settings/ledgers', 'members'),
    tab('/finance/categories', 'categories'),
    tab('/finance/tags', 'tags'),
    tab('/settings/mcp', 'ai', { also: ['/settings/mcp-connections'] }),
    tab('/settings/api-integration', 'api'),
    tab('/settings/export', 'transfer'),
    tab('/settings/admin', 'admin', { admin: true }),
  ] },
];

/** 側欄上方的六區。設定固定在最下面。 */
export const MAIN_SECTIONS = SECTIONS.slice(0, -1);
export const SETTINGS_SECTION = SECTIONS[SECTIONS.length - 1];
export const MORE_PATH = '/more';

const covers = (path: string, pathname: string) => pathname === path || pathname.startsWith(`${path}/`);
const tabCovers = (item: NavTab, pathname: string) => item.exact ? pathname === item.path : [item.path, ...(item.also ?? [])].some(path => covers(path, pathname));

/** 目前在哪一區。整區的網址一起判斷，例如 /stocks/dividends 屬於投資。不在任何一區時是 null。 */
export function sectionOf(pathname: string): NavSection | null {
  return SECTIONS.find(section => covers(section.path, pathname) || section.tabs.some(item => tabCovers(item, pathname)))
    // 之後在同一個資料夾新增的頁面，還沒列進分頁也算這一區。
    ?? SECTIONS.find(section => (section.id === 'invest' && pathname.startsWith('/stocks/'))
      || (section.id === 'settings' && covers('/settings', pathname)))
    ?? null;
}

export function tabOf(section: NavSection | null, pathname: string): NavTab | null {
  return section?.tabs.find(item => tabCovers(item, pathname)) ?? null;
}

/** 手機底部兩格可以選的目的地。`section` 代表整區，其餘只代表那一頁。 */
export const QUICK_NAV: Record<QuickNavId, { path: string; label: string; section?: SectionId }> = {
  transactions: { path: '/finance/transactions', label: 'ui.shell.nav.transactions', section: 'transactions' },
  invest: { path: '/stocks/portfolio', label: 'ui.shell.nav.invest', section: 'invest' },
  accounts: { path: '/finance/accounts', label: 'ui.shell.nav.accounts', section: 'accounts' },
  planning: { path: '/finance/budget', label: 'ui.shell.nav.planning', section: 'planning' },
  analysis: { path: '/finance/reports', label: 'ui.shell.nav.analysis', section: 'analysis' },
  calendar: { path: '/finance/calendar', label: 'ui.shell.tabs.calendar' },
  invoices: { path: '/finance/invoices', label: 'ui.shell.tabs.invoices' },
  goals: { path: '/finance/goals', label: 'ui.shell.quickNav.goals' },
  recurring: { path: '/finance/recurring', label: 'ui.shell.tabs.recurring' },
};

/** 底部導覽要亮哪一格。先比對單頁的格子，再比對整區；都不是就亮「更多」。 */
export function activeQuickNav(pathname: string, slots: readonly QuickNavId[]): 'home' | 'more' | QuickNavId {
  const section = sectionOf(pathname)?.id;
  if (section === 'home') return 'home';
  return slots.find(id => !QUICK_NAV[id].section && covers(QUICK_NAV[id].path, pathname))
    ?? slots.find(id => QUICK_NAV[id].section === section && section !== undefined)
    ?? 'more';
}
