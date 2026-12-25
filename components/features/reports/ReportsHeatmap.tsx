'use client';

import { ChevronRight } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useEffect, useMemo, useRef, useState } from 'react';
import { Heatmap } from '@/components/charts';
import { formatTiny, MASK } from '@/components/charts/format';
import { useT } from '@/components/i18n/I18nProvider';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Card, CardHeader } from '@/components/ui/Card';
import { SelectField } from '@/components/ui/Field';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useHideAmounts } from '@/lib/displayPreferences';
import { calendarYearRange, heatmapYears, rollingYearRange } from '@/lib/reportHeatmap';
import type { ReportRateInfo } from '@/types/api';
import { dayHref } from './links';
import type { Kind, Range } from './model';
import { RateNote } from './Options';
import { useHeatmap, type HeatmapData } from './useHeatmap';
import { useReportWords } from './words';

export interface ReportsHeatmapMeta { availableCurrencies?: string[]; currency?: ReportRateInfo }

/** 一整年每天的收支。支出和收入各一張，最近一年或近五年的某一年。 */
export default function ReportsHeatmap({ baseCurrency, today, timezone, onMeta }: {
  baseCurrency: string; /** 帳本時區的今天，和伺服器彙總的日期一致。 */ today: string; timezone: string; onMeta: (meta: ReportsHeatmapMeta | null) => void;
}) {
  const { t } = useT();
  const years = heatmapYears(today);
  const [chosen, setChosen] = useState('rolling');
  // 跨年或換帳本時區後，超出可選年份就回到最近一年。
  const choice = years.includes(Number(chosen)) ? chosen : 'rolling';
  const range = useMemo((): Range => {
    if (choice === 'rolling') return rollingYearRange(today);
    const { from, to } = calendarYearRange(Number(choice));
    return { from, to: to > today ? today : to }; // 今年只算到今天
  }, [choice, today]);
  const { data, error, retry } = useHeatmap(choice, range, baseCurrency);

  const report = useRef(onMeta);
  useEffect(() => { report.current = onMeta; });
  useEffect(() => { report.current(data && { availableCurrencies: data.availableCurrencies, currency: data.currency }); }, [data]);
  useEffect(() => () => report.current(null), []);

  return (
    <div className="rp-heat">
      <SelectField
        label={t('features.reports.heatmap.rangeLabel')} className="rp-heat-range" value={choice} onChange={(event) => setChosen(event.target.value)}
        options={[{ value: 'rolling', label: t('features.reports.heatmap.rollingYear') }, ...years.map((year) => ({ value: String(year), label: t('features.reports.heatmap.yearOption', { year }) }))]}
      />
      {data ? (
        <>
          <RateNote rate={data.currency} timezone={timezone} />
          <YearCard key={`expense${data.key}`} kind="expense" data={data} currency={baseCurrency} today={today} />
          <YearCard key={`income${data.key}`} kind="income" data={data} currency={baseCurrency} today={today} />
        </>
      ) : error ? <LoadErrorState error={error} onRetry={retry} /> : (
        <Loading className="grid gap-4">
          {[0, 1].map((i) => <Card key={i}><Skeleton className="h-6 w-28" /><Skeleton className="mt-4 h-48 w-full" /></Card>)}
        </Loading>
      )}
    </div>
  );
}

function YearCard({ kind, data, currency, today }: { kind: Kind; data: HeatmapData; currency: string; today: string }) {
  const { t, day } = useReportWords(currency, today);
  const [hidden] = useHideAmounts();
  const router = useRouter();
  const { daily, total } = data[kind];
  const [picked, setPicked] = useState<string | null>(null);
  const top = useMemo(() => Object.entries(daily).reduce<string | null>((best, [date, amount]) => (best === null || amount > daily[best] ? date : best), null), [daily]);
  const shown = picked ?? top;
  const amount = shown ? daily[shown] : undefined;
  const say = (value: number) => (hidden ? MASK : formatTiny(value, currency));
  const id = `rp-heat-${kind}`;
  return (
    <Card aria-labelledby={id} className="desktop:px-6">
      <CardHeader id={id} title={t(`ui.reports.heatmap.${kind}`)} />
      <Heatmap
        from={data.from} to={data.to} today={today} amounts={daily} total={total} currency={currency} tone={kind} countZero hidden={hidden} selected={picked ?? undefined}
        // 第一下看金額，同一天再點一下就打開。鍵盤移動時已經聽過金額，按 Enter 直接打開。
        onPick={(date, by) => { if (daily[date] !== undefined && (by === 'key' || date === picked)) router.push(dayHref(kind, date)); else setPicked(date); }}
      />
      <p className="rp-foot" aria-live="polite">
        {shown && (
          <>
            {!picked && <span className="text-text2">{t('ui.reports.most')}</span>}
            <span>{day(shown)}</span>
            {amount === undefined ? <span className="text-text2">{t(kind === 'income' ? 'ui.chart.noIncome' : 'ui.chart.noSpend')}</span> : (
              <>
                <b className="type-amount-row tabular-nums">{say(amount)}</b>
                <Link href={dayHref(kind, shown)} className="rp-link">{t('ui.home.heatmap.open')}<ChevronRight aria-hidden="true" /></Link>
              </>
            )}
          </>
        )}
      </p>
    </Card>
  );
}
