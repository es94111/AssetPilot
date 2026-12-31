'use client';

import { useId, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import styles from '../portfolio/invest.module.css';
import { checkRange, PERIODS, type Range } from './report';

/** 台股或美股、看多久。自訂的日期從面板選。 */
export function PerformanceFilters({ market, range, today, onMarket, onRange }: { market: 'TW' | 'US'; range: Range; today: string; onMarket: (market: 'TW' | 'US') => void; onRange: (range: Range) => void }) {
  const { t } = useT();
  const name = useId();
  const [picking, setPicking] = useState(false);
  const short = (date: string) => `${date.slice(0, 4) === today.slice(0, 4) ? '' : `${date.slice(0, 4)}/`}${Number(date.slice(5, 7))}/${Number(date.slice(8))}`;
  return (
    <div className="flex flex-wrap items-center gap-x-6 gap-y-2" role="group" aria-label={t('ui.invest.list.filters')}>
      <Segmented label={t('features.stocks.performance.filterMarket')} value={market} onChange={onMarket} className="max-tablet:w-full" options={[{ value: 'TW', label: t('features.stocks.common.marketTaiwan') }, { value: 'US', label: t('features.stocks.common.marketUs') }]} />
      <div role="radiogroup" aria-label={t('ui.invest.chart.period')} className={`${styles.periods} min-w-0 flex-1 basis-80 grid-cols-[repeat(auto-fit,minmax(2.75rem,1fr))]! desktop:max-w-xl`}>
        {PERIODS.map((key) => (
          <label key={key} className={styles.period}>
            <input type="radio" name={name} value={key} checked={range.period === key} onChange={() => onRange({ period: key, from: '', to: '' })} />{t(`ui.invest.perf.period.${key}`)}
          </label>
        ))}
        <button type="button" aria-pressed={range.period === 'custom'} className={`${styles.period} aria-pressed:bg-accent-soft aria-pressed:font-bold aria-pressed:text-accent-text px-2`} onClick={() => setPicking(true)}>
          {range.period === 'custom' ? `${short(range.from)}－${short(range.to)}` : t('ui.invest.perf.custom')}
        </button>
      </div>
      <Presence>{picking && <CustomRange range={range} today={today} onClose={() => setPicking(false)} onPick={(from, to) => { setPicking(false); onRange({ period: 'custom', from, to }); }} />}</Presence>
    </div>
  );
}

function CustomRange({ range, today, onClose, onPick }: { range: Range; today: string; onClose: () => void; onPick: (from: string, to: string) => void }) {
  const { t } = useT();
  const id = useId();
  const [from, setFrom] = useState(range.from), [to, setTo] = useState(range.to), [tried, setTried] = useState(false);
  const error = checkRange(from, to);
  return (
    <Sheet open onOpenChange={(open) => { if (!open) onClose(); }} title={t('ui.invest.perf.customTitle')} description={t('ui.invest.perf.customHint')} footer={<Button type="submit" form={id}>{t('ui.invest.perf.apply')}</Button>}>
      <form id={id} noValidate className="grid gap-4" onSubmit={(event) => { event.preventDefault(); setTried(true); if (!error) onPick(from, to); }}>
        <Field type="date" label={t('ui.tx.from')} value={from} max={today} onChange={(event) => setFrom(event.target.value)} />
        <Field type="date" label={t('ui.tx.to')} value={to} error={(tried || error === 'reversed' || error === 'long') && error ? t(`ui.invest.perf.error.${error}`) : undefined} onChange={(event) => setTo(event.target.value)} />
      </form>
    </Sheet>
  );
}
