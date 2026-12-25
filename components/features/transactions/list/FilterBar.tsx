'use client';

import { SlidersHorizontal } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SearchField } from '@/components/ui/Field';
import { AppliedChip, CategoryList, FilterChip, MenuItem, OptionList } from './FilterMenu';
import { datePresets, rangeText, splitIds, UNCATEGORIZED, type Filters } from './filters';
import type { Meta } from './model';
import MoreFilters from './MoreFilters';

const SEARCH_ID = 'transaction-search';
export const focusSearch = () => document.getElementById(SEARCH_ID)?.focus();

type Props = { filters: Filters; meta: Meta | null; today: string; onChange: (patch: Partial<Filters>) => void };

export default function FilterBar({ filters, meta, today, onChange }: Props) {
  const { t } = useT();
  const [moreOpen, setMoreOpen] = useState(false);
  const account = meta?.accounts.find(({ id }) => id === filters.accountId);
  const category = meta?.categories.find(({ id }) => id === filters.categoryId);
  const parent = meta?.categories.find(({ id }) => id === category?.parentId);
  const tagIds = splitIds(filters.tagIds);
  const tagNames = tagIds.flatMap((id) => meta?.tags.find((tag) => tag.id === id)?.name ?? []);
  const edit = () => setMoreOpen(true);

  const categoryName = !filters.categoryId ? '' : filters.categoryId === UNCATEGORIZED ? t('ui.tx.uncategorized')
    : !category ? t('ui.tx.chosenCategory')
      : filters.categoryMatch ? t('ui.tx.onlyParent', { name: category.name })
        : parent ? `${parent.name} › ${category.name}` : category.name;

  return (
    <div className="tx-filters">
      <KeywordField value={filters.keyword} onChange={(keyword) => onChange({ keyword })} />
      <div className="tx-chips">
        <DateChip filters={filters} today={today} onChange={onChange} />
        <FilterChip name={t('ui.tx.account')} value={filters.accountId && (account?.name ?? t('ui.tx.chosenAccount'))} onClear={() => onChange({ accountId: '' })}>
          {(close) => (
            <OptionList
              searchLabel={t('ui.tx.findAccount')} value={filters.accountId}
              options={(meta?.accounts ?? []).map(({ id, name, currency }) => ({ id, name, hint: currency && currency !== 'TWD' ? currency : undefined }))}
              onPick={(accountId) => { close(); onChange({ accountId }); }}
            />
          )}
        </FilterChip>
        <FilterChip name={t('ui.tx.category')} value={categoryName} onClear={() => onChange({ categoryId: '' })}>
          {(close) => (
            <CategoryList
              mode="filter" categories={meta?.categories ?? []} value={filters.categoryMatch ? '' : filters.categoryId}
              kind={filters.type === 'income' || filters.type === 'expense' ? filters.type : undefined}
              extra={[{ id: UNCATEGORIZED, name: t('ui.tx.uncategorized') }]}
              onPick={(categoryId) => { close(); onChange({ categoryId, categoryMatch: '' }); }}
            />
          )}
        </FilterChip>
        {filters.type && <AppliedChip onEdit={edit} onClear={() => onChange({ type: '' })}>{t(`ui.tx.type.${filters.type}`)}</AppliedChip>}
        {filters.tagIds && (
          <AppliedChip onEdit={edit} onClear={() => onChange({ tagIds: '' })}>
            {tagNames.length === tagIds.length ? tagNames.join(t(filters.tagMode ? 'ui.tx.tagJoinAll' : 'ui.tx.tagJoinAny')) : t('ui.tx.tagCount', { count: tagIds.length })}
          </AppliedChip>
        )}
        {filters.includedInStats && <AppliedChip onEdit={edit} onClear={() => onChange({ includedInStats: '' })}>{t('ui.tx.countedOnly')}</AppliedChip>}
        {filters.excludeTransfer && <AppliedChip onEdit={edit} onClear={() => onChange({ excludeTransfer: '' })}>{t('ui.tx.noTransfers')}</AppliedChip>}
        {filters.sort && <AppliedChip onEdit={edit} onClear={() => onChange({ sort: '' })}>{t(`ui.tx.sort.${filters.sort}`)}</AppliedChip>}
        <button type="button" className="tx-chip tx-chip-main tx-more-filters" aria-haspopup="dialog" title={t('ui.tx.more')} onClick={edit}>
          <SlidersHorizontal aria-hidden="true" strokeWidth={1.75} className="shrink-0" /><span>{t('ui.tx.more')}</span>
        </button>
      </div>
      <MoreFilters open={moreOpen} onClose={() => setMoreOpen(false)} filters={filters} tags={meta?.tags ?? []} onApply={onChange} />
    </div>
  );
}

/** 停下來 300 毫秒才查詢。注音選字中的內容不算，選好才查。 */
function KeywordField({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  const { t } = useT();
  const [draft, setDraft] = useState(value);
  const [composing, setComposing] = useState(false);
  const sent = useRef(value);
  const change = useRef(onChange);
  useEffect(() => { change.current = onChange; });

  // 從別處改了關鍵字（返回、清除篩選），輸入框要跟著變；自己剛送出的不用。
  useEffect(() => {
    if (value !== sent.current) setDraft(value);
    sent.current = value;
  }, [value]);
  useEffect(() => {
    if (composing || draft === sent.current) return;
    const timer = setTimeout(() => { sent.current = draft; change.current(draft); }, draft ? 300 : 0);
    return () => clearTimeout(timer);
  }, [draft, composing]);

  return (
    <SearchField
      id={SEARCH_ID} label={t('ui.tx.search')} value={draft} onChange={setDraft} className="tx-search" maxLength={100} aria-keyshortcuts="/"
      onCompositionStart={() => setComposing(true)} onCompositionEnd={() => setComposing(false)}
    />
  );
}

function DateChip({ filters, today, onChange }: Pick<Props, 'filters' | 'today' | 'onChange'>) {
  const { t } = useT();
  const { dateFrom, dateTo } = filters;
  const presets = datePresets(today);
  const preset = presets.find(({ from, to }) => from === dateFrom && to === dateTo);
  const range = dateFrom || dateTo ? rangeText(dateFrom, dateTo, today) : '';
  return (
    <FilterChip
      name={t('ui.tx.date')} onClear={() => onChange({ dateFrom: '', dateTo: '' })}
      value={range && (preset ? `${t(`ui.tx.preset.${preset.id}`)} ${range}` : range)}
    >
      {(close) => (
        <>
          <MenuItem selected={!range} onPick={() => { close(); onChange({ dateFrom: '', dateTo: '' }); }}>{t('ui.tx.allDates')}</MenuItem>
          {presets.map(({ id, from, to }) => (
            <MenuItem key={id} selected={id === preset?.id} hint={rangeText(from, to, today)} onPick={() => { close(); onChange({ dateFrom: from, dateTo: to }); }}>
              {t(`ui.tx.preset.${id}`)}
            </MenuItem>
          ))}
          <CustomRange from={dateFrom} to={dateTo} onApply={(from, to) => { close(); onChange({ dateFrom: from, dateTo: to }); }} />
        </>
      )}
    </FilterChip>
  );
}

function CustomRange({ from: givenFrom, to: givenTo, onApply }: { from: string; to: string; onApply: (from: string, to: string) => void }) {
  const { t } = useT();
  const [from, setFrom] = useState(givenFrom);
  const [to, setTo] = useState(givenTo);
  const reversed = Boolean(from && to && from > to);
  return (
    <form
      className="tx-range mt-1 grid gap-3 border-t border-line px-3 pt-3 pb-2"
      onSubmit={(event) => { event.preventDefault(); if (!reversed) onApply(from, to); }}
    >
      <Field type="date" label={t('ui.tx.from')} value={from} onChange={(event) => setFrom(event.target.value)} />
      <Field type="date" label={t('ui.tx.to')} value={to} onChange={(event) => setTo(event.target.value)} error={reversed && t('ui.tx.reversed')} />
      <Button type="submit" variant="outline" disabled={!from && !to}>{t('ui.tx.applyRange')}</Button>
    </form>
  );
}
