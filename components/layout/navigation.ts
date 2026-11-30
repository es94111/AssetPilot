import {
  KawaiiGridBentoIcon,
  KawaiiHomeIcon,
  KawaiiStockSproutIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';

export const MAIN_NAV = [
  { id: 'home', path: '/dashboard', label: 'mobileLegacy.home', icon: KawaiiHomeIcon },
  { id: 'transactions', path: '/finance/transactions', label: 'ux.bookkeeping', icon: KawaiiWalletIcon },
  { id: 'stocks', path: '/stocks/portfolio', label: 'features.common.stock', icon: KawaiiStockSproutIcon },
  { id: 'more', path: '/more', label: 'mobileLegacy.more', icon: KawaiiGridBentoIcon },
] as const;

export function activeMainSection(pathname: string): (typeof MAIN_NAV)[number]['id'] {
  if (pathname === '/dashboard') return 'home';
  if (pathname === '/finance/transactions' || pathname.startsWith('/finance/transactions/')) return 'transactions';
  if (pathname === '/stocks' || pathname.startsWith('/stocks/')) return 'stocks';
  return 'more';
}
