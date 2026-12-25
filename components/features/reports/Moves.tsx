'use client';

import { Deltas } from '@/components/charts';
import { Card, CardHeader } from '@/components/ui/Card';
import { categoryMoves } from './model';
import type { View } from './useReport';
import { after, useReportWords } from './words';

/** 和上一段比，哪幾類差最多。算不準或沒有得比時整塊不出現。 */
export function Moves({ view, today }: { view: View; today: string }) {
  const { query, data: { comparison }, aligned } = view;
  const { t, hidden, than } = useReportWords(query.currency, today);
  const moves = comparison && aligned ? categoryMoves(aligned.categoryBreakdown, comparison).filter(({ change }) => change !== 0) : null;
  if (!comparison || !moves?.length) return null;
  const items = moves.slice(0, 5).map(({ id, name, change, before, after }) => ({ id, name: name || t('ui.home.uncategorized'), change, before, after }));
  return (
    <Card aria-labelledby="rp-moves" className="desktop:px-6" data-testid="report-moves">
      <CardHeader id="rp-moves" title={t(`ui.reports.movesTitle.${query.kind}`, { than: after(than(query, comparison)) })} />
      <Deltas items={items} currency={query.currency} hidden={hidden} color={query.kind === 'expense' ? 'var(--expense-chart)' : 'var(--income)'} before={than(query, comparison)} />
    </Card>
  );
}
