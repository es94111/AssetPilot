'use client';

import { ChevronDown, ChevronLeft, ChevronRight } from 'lucide-react';
import { useEffect, useId, useState, useSyncExternalStore, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { IconButton } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { rangeText } from '../transactions/list/filters';
import { MenuItem } from '../transactions/list/FilterMenu';
import { periodRange, PERIODS, stepRange, type Kind, type Period, type Range } from './model';

type Change = (patch: { period: Period; from?: string; to?: string }) => void;

/** 六個期間、收支切換和箭頭排得進一行的寬度。用 em，字級放大時會自己收成一顆按鈕。 */
const ROOMY = '(min-width: 64em)';
const onRoomChange = (listener: () => void) => {
  const query = window.matchMedia(ROOMY);
  query.addEventListener('change', listener);
  return () => query.removeEventListener('change', listener);
};

export function KindSwitch({ value, onChange }: { value: Kind; onChange: (kind: Kind) => void }) {
  const { t } = useT();
  return <Segmented label={t('ui.home.spending.kind')} value={value} onChange={onChange} options={[{ value: 'expense', label: t('ui.chart.expense') }, { value: 'income', label: t('ui.chart.income') }]} />;
}

/**
 * 期間：電腦直接列出六個；平板與手機是一顆按鈕，打開面板來選。箭頭看前後一段。
 * 選「自訂」時先放進目前看的這一段。
 */
export function PeriodPicker({ period, range, today, name: written, onChange }: { period: Period; range: Range; today: string; /** 期間的說法，例如「12 月」。 */ name: string; onChange: Change }) {
  const { t } = useT();
  const name = useId();
  const roomy = useSyncExternalStore(onRoomChange, () => window.matchMedia(ROOMY).matches, () => true);
  const [open, setOpen] = useState(false);
  const pick = (id: Period) => onChange(id === 'custom' ? { period: id, ...range } : { period: id });
  const label = t(`ui.reports.period.${period}`);
  if (!roomy) {
    return (
      <Stepper {...{ period, range, today, onChange }}>
        <button type="button" className="rp-pick-main" aria-haspopup="dialog" aria-expanded={open} aria-label={`${t('ui.reports.period.label')}：${label} ${rangeText(range.from, range.to, today)}`} onClick={() => setOpen(true)}>
          <b>{label}</b><span>{rangeText(range.from, range.to, today)}</span><ChevronDown aria-hidden="true" />
        </button>
        <Sheet open={open} onOpenChange={setOpen} title={t('ui.reports.period.label')}>
          <div className="-mx-3">
            {PERIODS.map((id) => {
              const { from, to } = periodRange(id, today);
              return <MenuItem key={id} selected={id === period} hint={id === 'custom' ? undefined : rangeText(from, to, today)} onPick={() => { setOpen(false); pick(id); }}>{t(`ui.reports.period.${id}`)}</MenuItem>;
            })}
          </div>
        </Sheet>
      </Stepper>
    );
  }
  return (
    <>
      <div role="radiogroup" aria-label={t('ui.reports.period.label')} className="rp-periods">
        {PERIODS.map((id) => (
          <label key={id}>
            <input type="radio" name={name} data-ui="" className="sr-only" value={id} checked={id === period} onChange={() => pick(id)} />{t(`ui.reports.period.${id}`)}
          </label>
        ))}
      </div>
      <Stepper {...{ period, range, today, onChange }}><span aria-live="polite">{written}</span></Stepper>
    </>
  );
}

/** 自訂的起訖日。兩個日期都對、順序也對才會查詢，打到一半不會跳來跳去。 */
export function CustomRange({ range, onChange }: { range: Range; onChange: (range: Range) => void }) {
  const { t } = useT();
  const [draft, setDraft] = useState(range);
  useEffect(() => setDraft({ from: range.from, to: range.to }), [range.from, range.to]);
  const ready = (date: string) => isCalendarIsoDate(date) && date >= '1970';
  const reversed = ready(draft.from) && ready(draft.to) && draft.from > draft.to;
  const edit = (patch: Partial<Range>) => {
    const next = { ...draft, ...patch };
    setDraft(next);
    if (ready(next.from) && ready(next.to) && next.from <= next.to) onChange(next);
  };
  return (
    <div className="rp-custom">
      <Field type="date" label={t('ui.tx.from')} value={draft.from} onChange={(event) => edit({ from: event.target.value })} />
      <Field type="date" label={t('ui.tx.to')} value={draft.to} onChange={(event) => edit({ to: event.target.value })} error={reversed && t('ui.tx.reversed')} />
    </div>
  );
}

/** 往前、往後看同樣長的一段。還沒到的期間不能翻過去。 */
export function Stepper({ period, range, today, onChange, children }: { period: Period; range: Range; today: string; onChange: Change; children: ReactNode }) {
  const { t } = useT();
  const step = (direction: -1 | 1) => {
    const next = stepRange(period, range, today, direction);
    return next ? () => onChange(next.period === 'custom' ? next : { period: next.period }) : null;
  };
  const back = step(-1), forward = step(1);
  return (
    <div className="rp-step" role="group" aria-label={t('ui.reports.step')}>
      <IconButton label={t('ui.reports.previous')} icon={<ChevronLeft strokeWidth={1.75} />} disabled={!back} onClick={() => back?.()} />
      {children}
      <IconButton label={t('ui.reports.next')} icon={<ChevronRight strokeWidth={1.75} />} disabled={!forward} onClick={() => forward?.()} />
    </div>
  );
}
