'use client';

import { ChevronRight } from 'lucide-react';
import Link from 'next/link';
import { useMemo, useState } from 'react';
import { Bars, Line } from '@/components/charts';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Segmented } from '@/components/ui/Segmented';
import { endOfMonth } from '@/lib/calendarDates';
import { shortDate } from '../home/format';
import { dayHref, rangeHref } from './links';
import { biggest, dailyPoints, monthlyPoints } from './model';
import type { View } from './useReport';
import { useReportWords } from './words';

export type Grain = 'day' | 'month';
/** 每日的長條超過這麼多天就太細，改用折線。 */
const MOST_BARS = 92;

/** 每日或每月的金額。點一根長條，下面寫那天多少，再決定要不要看明細。 */
export function Trend({ view, grain, today, onGrain, onLonger }: { view: View; grain: Grain; today: string; onGrain: (grain: Grain) => void; onLonger: () => void }) {
  const { query: { kind, from, to, currency }, data } = view;
  const { t, hidden, day, month } = useReportWords(currency, today);
  const [chosen, setChosen] = useState<string | null>(null);
  const points = useMemo(
    () => (grain === 'day' ? dailyPoints(data.dailyMap, { from, to }, today) : monthlyPoints(data.monthlyMap, { from, to }, today)),
    [data, from, to, grain, today],
  );
  const color = kind === 'expense' ? 'var(--expense-chart)' : 'var(--income)';
  const name = t(`ui.chart.${kind}`);
  const series = useMemo(() => [{ id: kind, name, color }], [kind, name, color]);
  const groups = useMemo(() => points.ids.map((id, i) => ({
    id, values: [points.values[i]],
    label: grain === 'day' ? shortDate(id) : t('ui.chart.month', { month: Number(id.slice(5)) }),
    title: grain === 'day' ? day(id) : month(id),
  })), [points, grain, t, day, month]);
  const lines = useMemo(() => [{ id: kind, name, color, values: points.values }], [kind, name, color, points]);

  const top = biggest(points);
  const picked = chosen !== null && points.ids.includes(chosen) ? chosen : null;
  const shown = picked ?? top?.id ?? null;
  const amount = shown ? points.values[points.ids.indexOf(shown)] : null;
  // 看整個月時，頭尾不能超出選好的期間，點進去的合計才會一樣。
  const range = shown && grain === 'month' ? { from: `${shown}-01` < from ? from : `${shown}-01`, to: endOfMonth(`${shown}-01`) > to ? to : endOfMonth(`${shown}-01`) } : null;
  const one = grain === 'month' && points.ids.length === 1;
  return (
    <Card aria-labelledby="rp-trend" className="desktop:px-6">
      <CardHeader
        id="rp-trend" className="gap-y-4" title={t(`ui.reports.trend.${kind}${grain === 'day' ? 'Day' : 'Month'}`)}
        action={<Segmented label={t('ui.reports.grain.label')} value={grain} onChange={onGrain} options={[{ value: 'day', label: t('ui.reports.grain.day') }, { value: 'month', label: t('ui.reports.grain.month') }]} className="rp-grain" />}
      />
      {one ? (
        <div className="rp-one">
          <p className="type-body text-text2">{t('ui.reports.oneMonth')}</p>
          <Button type="button" variant="outline" onClick={onLonger}>{t('ui.reports.seeLonger')}</Button>
        </div>
      ) : grain === 'day' && points.ids.length > MOST_BARS
        ? <Line dates={points.ids} series={lines} currency={currency} area hidden={hidden} />
        : <Bars series={series} groups={groups} currency={currency} hidden={hidden} rest={shown ? points.ids.indexOf(shown) : undefined} onPick={(index) => setChosen(points.ids[index])} />}
      <p className="rp-foot" aria-live="polite">
        {shown && amount !== null && (
          <>
            {!picked && <span className="text-text2">{t('ui.reports.most')}</span>}
            <span>{grain === 'day' ? day(shown) : month(shown)}</span>
            <Money value={amount} currency={currency} className="type-amount-row" />
            {amount > 0 && <Link href={range ? rangeHref(kind, range) : dayHref(kind, shown)} className="rp-link">{t(range ? 'ui.reports.seeMonth' : 'ui.home.heatmap.open')}<ChevronRight aria-hidden="true" /></Link>}
          </>
        )}
      </p>
    </Card>
  );
}
