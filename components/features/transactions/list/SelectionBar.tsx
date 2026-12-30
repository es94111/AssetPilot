'use client';

import { CalendarDays, Shapes, Tags, Trash2, X } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import BatchDialog, { type BatchMode } from './BatchDialog';
import { netOf, type Meta, type Names, type Tx } from './model';

/** 選取後出現在底部的操作列。表格不會因為按鈕出現而往下跳。 */
export default function SelectionBar({ selected, total, meta, nameOf, today, onSelectAll, isCurrent, onDrop, onClear }: {
  selected: ReadonlyMap<string, Tx>; total: number; meta: Meta; nameOf: (tx: Tx) => Names; today: string;
  onSelectAll: () => Promise<void>; isCurrent: (rows: readonly Tx[]) => boolean; onDrop: (ids: string[]) => void; onClear: () => void;
}) {
  const { t } = useT();
  const show = useToast();
  const [mode, setMode] = useState<BatchMode | null>(null);
  const [busy, setBusy] = useState(false);
  const rows = [...selected.values()];
  const none = rows.length === 0;
  if (mode && none) setMode(null); // 選取的都被別處刪掉了，沒有東西可以確認

  async function selectAll() {
    setBusy(true);
    try {
      await onSelectAll();
    } catch (error) {
      show(error instanceof TypeError ? t('ui.tx.batch.allFailed') : (error as Error).message, 'error');
    }
    setBusy(false);
  }

  const actions = [
    { mode: 'category', icon: Shapes, label: t('ui.tx.batch.category') },
    { mode: 'tags', icon: Tags, label: t('ui.tx.batch.tags') },
    { mode: 'date', icon: CalendarDays, label: t('ui.tx.batch.date') },
    { mode: 'delete', icon: Trash2, label: t('ui.tx.batch.delete') },
  ] as const;

  return (
    <div className="tx-bar" role="region" aria-label={t('ui.tx.batch.bar')}>
      <div className="tx-bar-info">
        <IconButton label={t('ui.tx.batch.clear')} icon={<X />} onClick={onClear} />
        <p aria-live="polite">
          <b>{t(none ? 'ui.tx.batch.none' : 'ui.tx.batch.selected', { count: rows.length.toLocaleString('zh-TW') })}</b>
          {!none && <Money value={netOf(rows)} sign="always" className="tx-bar-sum" />}
        </p>
        {total > rows.length && (
          <Button type="button" variant="link" className="px-2" loading={busy} onClick={selectAll}>{t('ui.tx.batch.selectAll', { count: total.toLocaleString('zh-TW') })}</Button>
        )}
      </div>
      <div className="tx-bar-actions">
        {actions.map(({ mode: next, icon: Icon, label }) => (
          <Button key={next} type="button" variant={next === 'delete' ? 'destructive' : 'outline'} disabled={none || busy} onClick={() => setMode(next)}>
            <Icon strokeWidth={1.75} aria-hidden="true" />{label}
          </Button>
        ))}
      </div>
      <Presence>{mode && (
        <BatchDialog
          mode={mode} rows={rows} meta={meta} nameOf={nameOf} today={today} isCurrent={isCurrent} onClose={() => setMode(null)}
          onDone={(left) => { setMode(null); if (left.length) onDrop(rows.filter((tx) => !left.includes(tx)).map((tx) => tx.id)); else onClear(); }}
        />
      )}</Presence>
    </div>
  );
}
