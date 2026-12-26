'use client';

import { useMemo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { rangeText, shortDate } from '../transactions/list/filters';
import type { StatementRow } from './statement';

const SHOWN = 5;

/** 前五筆和總數。送出以前讓人看得出日期、方向、金額有沒有讀對。 */
export function Preview({ rows, today }: { rows: readonly StatementRow[]; today: string }) {
  const { t } = useT();
  const good = useMemo(() => rows.filter((row) => !row.problem), [rows]);
  const dates = useMemo(() => good.map((row) => row.date).sort(), [good]);
  if (!good.length) return null;
  const now = today || dates[dates.length - 1];
  const income = good.filter((row) => row.amount > 0).length;
  return (
    <section aria-labelledby="reconcile-preview" className="border-t border-line pt-4">
      <h3 id="reconcile-preview" className="type-section">{t('ui.reconcile.preview.title', { count: good.length })}</h3>
      <p className="type-body mt-0.5 text-text2">{t('ui.reconcile.preview.summary', { range: rangeText(dates[0], dates[dates.length - 1], now), income, expense: good.length - income })}</p>
      <ul className="mt-2">
        {good.slice(0, SHOWN).map((row) => (
          <li key={row.line} className="rec-preview">
            <span className="type-sub w-14 shrink-0 text-text2 tabular-nums">{shortDate(row.date, now)}</span>
            <span className="type-body min-w-0 flex-1 basis-32 [overflow-wrap:anywhere]">{row.description || t('ui.reconcile.item.noText')}</span>
            <Money value={Math.abs(row.amount)} kind={row.amount > 0 ? 'income' : 'expense'} format="price" className="type-amount-row ms-auto" />
          </li>
        ))}
      </ul>
      <p className="type-sub mt-2 text-text2">{t('ui.reconcile.preview.check')}</p>
    </section>
  );
}
