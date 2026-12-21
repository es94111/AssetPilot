import {
  KawaiiBankBuildingIcon,
  KawaiiBudgetJarIcon,
  KawaiiCalendarSakuraIcon,
  KawaiiGoalStarIcon,
  KawaiiGridBentoIcon,
  KawaiiHomeIcon,
  KawaiiReportPieIcon,
  KawaiiStockSproutIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';
import { DEFAULT_PRIMARY_NAV_IDS, type PrimaryNavId } from '@/lib/navigationPreferences';

export const PRIMARY_NAV_OPTIONS = [
  { id: 'home', path: '/dashboard', label: 'mobileLegacy.home', icon: KawaiiHomeIcon },
  { id: 'transactions', path: '/finance/transactions', label: 'ux.bookkeeping', icon: KawaiiWalletIcon },
  { id: 'stocks', path: '/stocks/portfolio', label: 'features.common.stock', icon: KawaiiStockSproutIcon },
  { id: 'budget', path: '/finance/budget', label: 'nav.budget', icon: KawaiiBudgetJarIcon },
  { id: 'accounts', path: '/finance/accounts', label: 'nav.accounts', icon: KawaiiBankBuildingIcon },
  { id: 'reports', path: '/finance/reports', label: 'nav.reports', icon: KawaiiReportPieIcon },
  { id: 'calendar', path: '/finance/calendar', label: 'nav.calendar', icon: KawaiiCalendarSakuraIcon },
  { id: 'goals', path: '/finance/goals', label: 'nav.goals', icon: KawaiiGoalStarIcon },
] as const;

export const MORE_NAV_ITEM = {
  id: 'more',
  path: '/more',
  label: 'mobileLegacy.more',
  icon: KawaiiGridBentoIcon,
} as const;

export const DEFAULT_MAIN_NAV = DEFAULT_PRIMARY_NAV_IDS
  .map(id => PRIMARY_NAV_OPTIONS.find(item => item.id === id)!) as readonly typeof PRIMARY_NAV_OPTIONS[number][];

export function getMainNavItems(ids: readonly PrimaryNavId[]) {
  return ids.map(id => PRIMARY_NAV_OPTIONS.find(item => item.id === id)!).filter(Boolean);
}

function matchesDestination(id: PrimaryNavId, pathname: string) {
  const destination = PRIMARY_NAV_OPTIONS.find(item => item.id === id);
  if (!destination) return false;
  return pathname === destination.path || pathname.startsWith(`${destination.path}/`);
}

export function activeMainSection(pathname: string, navIds: readonly PrimaryNavId[] = DEFAULT_PRIMARY_NAV_IDS): PrimaryNavId | 'more' {
  return navIds.find(id => matchesDestination(id, pathname)) || 'more';
}
