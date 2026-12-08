'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import Disclosure from '@/components/ui/Disclosure';
import {
  KawaiiCoinBadge,
  KawaiiDividendCoinIcon,
  KawaiiReportPieIcon,
  KawaiiSettingsFlowerIcon,
  KawaiiStockSproutIcon,
  KawaiiTrendUpIcon,
} from '@/components/icons/KawaiiIcons';

const views = [
  { path: '/stocks/portfolio', label: 'mobileLegacy.holdings', Icon: KawaiiStockSproutIcon },
  { path: '/stocks/transactions', label: 'mobileLegacy.transactions', Icon: KawaiiCoinBadge },
  { path: '/stocks/dividends', label: 'mobileLegacy.dividends', Icon: KawaiiDividendCoinIcon },
  { path: '/stocks/realized', label: 'mobileLegacy.returns', Icon: KawaiiTrendUpIcon },
] as const;

const returnsViews = [
  { path: '/stocks/realized', label: 'features.stocks.tabs.realized', Icon: KawaiiCoinBadge },
  { path: '/stocks/performance', label: 'features.stocks.tabs.performance', Icon: KawaiiReportPieIcon },
] as const;

export default function StocksTabNav({ tools }: { tools?: ReactNode }) {
  const pathname = usePathname();
  const { t } = useT();
  const isReturns = returnsViews.some(({ path }) => pathname === path);

  return (
    <div className="space-y-3">
      <nav
        aria-label={t('ux.stockView')}
        className="grid grid-cols-2 gap-1.5 rounded-2xl border border-[var(--border)] bg-[var(--surface-subtle)] p-1.5 sm:grid-cols-4"
      >
        {views.map(({ path, label, Icon }) => {
          const active = path === pathname || (isReturns && path === '/stocks/realized');
          return (
            <Link
              key={path}
              href={path}
              aria-current={path === pathname ? 'page' : active ? 'location' : undefined}
              className={`flex min-h-11 min-w-0 items-center justify-center gap-1.5 break-words rounded-xl px-2.5 py-2 text-center text-sm leading-tight transition-colors duration-150 focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)] ${
                active
                  ? 'border border-[color-mix(in_srgb,var(--primary)_24%,transparent)] bg-[var(--surface)] font-semibold text-[var(--primary-solid)] shadow-sm dark:text-[var(--primary)]'
                  : 'border border-transparent font-medium text-[var(--text-secondary)] hover:bg-[var(--surface-hover)] hover:text-[var(--text)]'
              }`}
            >
              <Icon size={17} className="shrink-0" aria-hidden="true" />
              <span className="min-w-0">{t(label)}</span>
            </Link>
          );
        })}
      </nav>
      {isReturns && (
        <nav aria-label={t('mobileLegacy.returns')} className="flex flex-wrap gap-2">
          {returnsViews.map(({ path, label, Icon }) => {
            const active = pathname === path;
            return (
              <Link
                key={path}
                href={path}
                aria-current={active ? 'page' : undefined}
                className={`inline-flex min-h-11 items-center gap-1.5 rounded-full px-4 py-2 text-sm font-medium transition-colors duration-150 focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)] ${
                  active
                    ? 'border border-[color-mix(in_srgb,var(--primary)_28%,transparent)] bg-[var(--primary-light-bg)] font-semibold text-[var(--primary-solid)] shadow-sm dark:text-[var(--primary)]'
                    : 'border border-[var(--border)] bg-[var(--surface)] text-[var(--text-secondary)] hover:bg-[var(--surface-hover)] hover:text-[var(--text)]'
                }`}
              >
                <Icon size={16} className="shrink-0" aria-hidden="true" />
                <span>{t(label)}</span>
              </Link>
            );
          })}
        </nav>
      )}
      {pathname !== '/stocks/settings' && (
        <Disclosure title={t('ux.stockTools')} className="max-w-xl">
          <div className="flex flex-wrap items-center gap-2">
            <Link
              className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-[var(--border)] bg-[var(--surface)] px-3.5 py-2 text-sm font-medium text-[var(--text-secondary)] transition hover:bg-[var(--surface-hover)] hover:text-[var(--text)]"
              href="/stocks/settings"
            >
              <KawaiiSettingsFlowerIcon size={16} aria-hidden="true" />
              <span>{t('nav.stocksSettings')}</span>
            </Link>
            {tools}
          </div>
        </Disclosure>
      )}
    </div>
  );
}
