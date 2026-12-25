import {
  ArrowLeftRight, Bell, Bot, CalendarClock, CalendarDays, ChartColumn, ChartLine, ChartPie, CircleHelp, Coins, Download,
  FileCheck, House, KeyRound, LayoutGrid, List, PiggyBank, ReceiptText, Repeat, Settings, ShieldCheck,
  Shapes, SlidersHorizontal, Table2, Tag, Target, TrendingUp, UserRound, Users, Wallet, Webhook,
} from 'lucide-react';
import type { SectionId } from './navigation';

export type NavIcon = typeof House;

export const SECTION_ICONS: Record<SectionId, NavIcon> = {
  home: House,
  transactions: ReceiptText,
  accounts: Wallet,
  invest: ChartLine,
  planning: Target,
  analysis: ChartColumn,
  settings: Settings,
};

const PAGE_ICONS: Record<string, NavIcon> = {
  '/dashboard': House,
  '/finance/transactions': List,
  '/finance/calendar': CalendarDays,
  '/finance/invoices': ReceiptText,
  '/finance/reconciliation': FileCheck,
  '/finance/accounts': Wallet,
  '/stocks/portfolio': ChartPie,
  '/stocks/transactions': ArrowLeftRight,
  '/stocks/dividends': Coins,
  '/stocks/realized': TrendingUp,
  '/stocks/performance': ChartLine,
  '/stocks/settings': CalendarClock,
  '/stocks/portfolio#stock-settings': SlidersHorizontal,
  '/finance/budget': PiggyBank,
  '/finance/goals': Target,
  '/finance/recurring': Repeat,
  '/finance/reports': ChartColumn,
  '/finance/info-board': Table2,
  '/settings': Settings,
  '/settings/account': UserRound,
  '/settings/notifications': Bell,
  '/settings/ledgers': Users,
  '/finance/categories': Shapes,
  '/finance/tags': Tag,
  '/settings/mcp': Bot,
  '/settings/mcp-connections': KeyRound,
  '/settings/api-integration': Webhook,
  '/settings/export': Download,
  '/settings/admin': ShieldCheck,
  '/api-credits': CircleHelp,
  '/privacy': CircleHelp,
  '/terms': CircleHelp,
};

export const pageIcon = (path: string): NavIcon => PAGE_ICONS[path] ?? LayoutGrid;
