'use client';

import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Chip } from '@/components/ui/Chip';
import { SelectField } from '@/components/ui/Field';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { Switch } from '@/components/ui/Switch';
import { SORTS, splitIds, toggleId, TYPES, type Filters } from './filters';
import type { Tag } from './model';

const KEYS = ['type', 'tagIds', 'tagMode', 'includedInStats', 'excludeTransfer', 'sort'] as const;
type Draft = Pick<Filters, (typeof KEYS)[number]>;
const draftOf = (filters: Filters) => Object.fromEntries(KEYS.map((key) => [key, filters[key]])) as Draft;

/** 不常用的條件：類型、標籤、計入統計、排序。按「套用」才查，改到一半可以放棄。 */
export default function MoreFilters({ open, onClose, filters, tags, onApply }: {
  open: boolean; onClose: () => void; filters: Filters; tags: Tag[]; onApply: (patch: Partial<Filters>) => void;
}) {
  const { t } = useT();
  const [draft, setDraft] = useState<Draft>(() => draftOf(filters));
  useEffect(() => { if (open) setDraft(draftOf(filters)); }, [open]); // eslint-disable-line react-hooks/exhaustive-deps -- 只在打開時帶入
  const set = (patch: Partial<Draft>) => setDraft((current) => ({ ...current, ...patch }));
  const chosen = splitIds(draft.tagIds);
  const shown = tags.filter((tag) => tag.isActive || chosen.includes(tag.id));
  const noTransfers = Boolean(draft.includedInStats || draft.excludeTransfer);

  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next) onClose(); }} title={t('ui.tx.more')} className="tx-sheet"
      footer={(
        <>
          <Button type="button" variant="ghost" onClick={() => setDraft({ type: '', tagIds: '', tagMode: '', includedInStats: '', excludeTransfer: '', sort: '' })}>{t('ui.tx.resetMore')}</Button>
          <Button type="button" onClick={() => { onApply(draft); onClose(); }}>{t('ui.tx.apply')}</Button>
        </>
      )}
    >
      <div className="space-y-6">
        <SelectField
          label={t('ui.tx.typeLabel')} value={draft.type}
          onChange={(event) => set({ type: event.target.value })}
          options={[{ value: '', label: t('ui.tx.type.all') }, ...TYPES.map((type) => ({ value: type, label: t(`ui.tx.type.${type}`), disabled: type === 'transfer' && noTransfers }))]}
        />
        <SelectField
          label={t('ui.tx.sortLabel')} value={draft.sort} onChange={(event) => set({ sort: event.target.value })}
          options={SORTS.map((sort) => ({ value: sort, label: t(`ui.tx.sort.${sort || 'date_desc'}`) }))}
        />
        <div role="group" aria-label={t('ui.tx.tag')}>
          <p className="mb-2 text-sm leading-5 font-semibold">{t('ui.tx.tag')}</p>
          {shown.length === 0 ? <p className="type-body text-text2">{t('ui.tx.noTags')}</p> : (
            <div className="flex flex-wrap gap-2">
              {shown.map((tag) => (
                <Chip key={tag.id} selected={chosen.includes(tag.id)} onClick={() => set({ tagIds: toggleId(chosen, tag.id).join(',') })}>{tag.name}</Chip>
              ))}
            </div>
          )}
          {chosen.length > 1 && (
            <Segmented
              className="mt-3" label={t('ui.tx.tagModeLabel')} value={draft.tagMode || 'any'} onChange={(mode) => set({ tagMode: mode === 'all' ? 'all' : '' })}
              options={[{ value: 'any', label: t('ui.tx.tagAny') }, { value: 'all', label: t('ui.tx.tagAll') }]}
            />
          )}
        </div>
        <div className="divide-y divide-line border-y border-line">
          <Switch
            label={t('ui.tx.countedOnly')} hint={t('ui.tx.countedHint')} checked={draft.includedInStats === '1'}
            onChange={(on) => set({ includedInStats: on ? '1' : '', ...(on && draft.type === 'transfer' && { type: '' }) })}
          />
          <Switch
            label={t('ui.tx.noTransfers')} checked={noTransfers} disabled={draft.includedInStats === '1'}
            onChange={(on) => set({ excludeTransfer: on ? '1' : '', ...(on && draft.type === 'transfer' && { type: '' }) })}
          />
        </div>
      </div>
    </Sheet>
  );
}
