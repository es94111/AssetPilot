'use client';

import { useState, type ReactNode } from 'react';
import { FilterChip, MenuItem, OptionList } from '@/components/features/transactions/list/FilterMenu';
import '@/components/features/transactions/list/tx.css';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SearchField } from '@/components/ui/Field';
import type { Holding } from './model';
import { stockName, type RecordFilter } from './records';
import { useTyping } from './useUrlState';

const short = (date: string, today: string) => `${date.slice(0, 4) === today.slice(0, 4) ? '' : `${date.slice(0, 4)}/`}${Number(date.slice(5, 7))}/${Number(date.slice(8))}`;

/** 搜尋、個股、日期。樣子和交易明細頁相同。leading 放在搜尋框前面，例如「全部、買進、賣出」。 */
export function RecordFilters({ stocks, filter, today, dates = true, onChange, children }: {
  stocks: readonly Holding[]; filter: RecordFilter; today: string; /** 有沒有日期可以選。 */ dates?: boolean;
  onChange: (patch: Partial<RecordFilter>) => void; children?: ReactNode;
}) {
  const { t } = useT();
  const typing = useTyping(filter.keyword, (keyword) => onChange({ keyword }));
  const stock = stocks.find(({ id }) => id === filter.stockId);
  const year = Number(today.slice(0, 4));
  const presets = [year, year - 1].map((value) => ({ value, from: `${value}-01-01`, to: `${value}-12-31` }));
  const { from, to } = filter;
  const whole = presets.find((preset) => preset.from === from && preset.to === to);
  const range = whole ? t('ui.invest.list.year', { year: whole.value })
    : from && to ? `${short(from, today)}－${short(to, today)}` : from ? t('ui.invest.list.since', { date: short(from, today) }) : to ? t('ui.invest.list.until', { date: short(to, today) }) : '';
  return (
    <div role="search" aria-label={t('ui.invest.list.filters')}>
    <div className="tx-filters">
      {children}
      <SearchField label={t('ui.invest.list.search')} className="tx-search" maxLength={100} {...typing} />
      <FilterChip name={t('ui.invest.list.stock')} value={filter.stockId && (stock ? stockName(stock) : t('ui.invest.list.unknownStock'))} onClear={() => onChange({ stockId: '' })}>
        {(close) => (
          <OptionList
            searchLabel={t('ui.invest.list.search')} value={filter.stockId} onPick={(stockId) => { close(); onChange({ stockId }); }}
            options={stocks.map((item) => ({ id: item.id, name: item.name && item.name !== item.symbol ? `${item.name} ${item.symbol}` : item.symbol, hint: item.market === 'US' ? t('features.stocks.common.marketUs') : undefined }))}
          />
        )}
      </FilterChip>
      {dates && (
        <FilterChip name={t('ui.invest.list.date')} value={range} onClear={() => onChange({ from: '', to: '' })}>
          {(close) => {
            const pick = (next: { from: string; to: string }) => { close(); onChange(next); };
            return (
              <>
                <MenuItem selected={!range} onPick={() => pick({ from: '', to: '' })}>{t('ui.invest.list.allDates')}</MenuItem>
                {presets.map((preset) => <MenuItem key={preset.value} selected={preset === whole} onPick={() => pick(preset)}>{t('ui.invest.list.year', { year: preset.value })}</MenuItem>)}
                <DateRange from={from} to={to} onApply={(a, b) => pick({ from: a, to: b })} />
              </>
            );
          }}
        </FilterChip>
      )}
    </div>
    </div>
  );
}

function DateRange({ from: first, to: last, onApply }: { from: string; to: string; onApply: (from: string, to: string) => void }) {
  const { t } = useT();
  const [from, setFrom] = useState(first), [to, setTo] = useState(last);
  const reversed = Boolean(from && to && from > to);
  return (
    <form className="tx-range mt-1 grid gap-3 border-t border-line px-3 pt-3 pb-2" onSubmit={(event) => { event.preventDefault(); if (!reversed) onApply(from, to); }}>
      <Field type="date" label={t('ui.tx.from')} value={from} onChange={(event) => setFrom(event.target.value)} />
      <Field type="date" label={t('ui.tx.to')} value={to} onChange={(event) => setTo(event.target.value)} error={reversed && t('ui.tx.reversed')} />
      <Button type="submit" variant="outline" disabled={!from && !to}>{t('ui.tx.applyRange')}</Button>
    </form>
  );
}
