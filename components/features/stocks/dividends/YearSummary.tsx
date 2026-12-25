'use client';

import { ChevronLeft, ChevronRight, Info } from 'lucide-react';
import { useMemo } from 'react';
import { Bars } from '@/components/charts';
import { useT } from '@/components/i18n/I18nProvider';
import { IconButton } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { useHideAmounts } from '@/lib/displayPreferences';
import styles from '../shared/tabs.module.css';
import type { DividendYear } from './dividendYear';

/** 這一年已經領多少、還會領多少。 */
export function YearTotal({ year, data, first, last, onYear }: { year: number; data: DividendYear; first: number; last: number; onYear: (year: number) => void }) {
  const { t } = useT();
  const coming = data.totalWaiting + data.totalEstimated;
  return (
    <section aria-label={t('ui.invest.div.summary', { year })} data-testid="dividend-year">
      <div className="flex flex-wrap items-center gap-x-1">
        <p className="type-body font-medium text-text2" aria-live="polite">{t('ui.invest.div.receivedIn', { year })}</p>
        {first < last && (
          <span className="-my-2 inline-flex">
            <IconButton label={t('ui.invest.div.earlier')} icon={<ChevronLeft />} disabled={year <= first} onClick={() => onYear(year - 1)} />
            <IconButton label={t('ui.invest.div.later')} icon={<ChevronRight />} disabled={year >= last} onClick={() => onYear(year + 1)} />
          </span>
        )}
      </div>
      <p className={styles.hero} data-testid="dividend-received"><Money value={data.totalReceived} symbol fit /></p>
      {coming > 0 && <p className="type-body text-text2">{t('ui.invest.div.coming')} <Money value={coming} className="font-semibold text-text" /></p>}
      {data.missingRates.length > 0 && <p className="type-sub text-warn">{t('ui.invest.div.noRate', { currency: data.missingRates.join('、') })}</p>}
    </section>
  );
}

/** 12 個月的長條：已領、等入帳、預估。點一個月會移到那個月的紀錄。 */
export function YearChart({ year, data, today, onMonth }: { year: number; data: DividendYear; today: string; onMonth: (month: number) => void }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const { received, waiting, estimated, totalWaiting, totalEstimated } = data;
  const now = year === Number(today.slice(0, 4)) ? Number(today.slice(5, 7)) - 1 : undefined;
  // 不會發生的狀態不放進圖例。
  const parts = useMemo(() => [
    { id: 'received', name: t('ui.invest.div.received'), color: 'var(--income)', values: received },
    ...(totalWaiting > 0 ? [{ id: 'waiting', name: t('ui.invest.div.waiting'), color: 'color-mix(in srgb, var(--income) 45%, var(--surface))', values: waiting }] : []),
    ...(totalEstimated > 0 ? [{ id: 'estimated', name: t('ui.invest.div.estimated'), color: 'var(--text2)', hatched: true, values: estimated }] : []),
  ], [t, received, waiting, estimated, totalWaiting, totalEstimated]);
  const groups = useMemo(() => Array.from({ length: 12 }, (_, i) => ({
    id: `${year}-${i + 1}`, label: t('ui.invest.list.month', { month: i + 1 }), title: t('ui.invest.list.yearMonth', { year, month: i + 1 }), values: parts.map((part) => part.values[i]),
  })), [year, parts, t]);
  return (
    <Card>
      <CardHeader title={t('ui.invest.div.byMonth')} />
      <Bars mode="stack" series={parts} groups={groups} hidden={hidden} height={220} rest={now} onPick={onMonth} emptyText={t('ui.invest.div.noneInYear', { year })} />
      {totalEstimated > 0 && <p className="type-sub mt-3 flex gap-2 text-text2"><Info aria-hidden="true" strokeWidth={1.75} className="size-4 shrink-0 translate-y-0.5" /><span>{t('ui.invest.div.estimatedHint')}</span></p>}
    </Card>
  );
}
