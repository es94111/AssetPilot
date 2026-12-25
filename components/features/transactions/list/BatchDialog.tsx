'use client';

import { ArrowRight } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Chip } from '@/components/ui/Chip';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Segmented } from '@/components/ui/Segmented';
import { useToast } from '@/components/ui/Toast';
import { apiPost, ApiResponseError, isUncertain, notifyDataChanged } from '@/lib/clientApi';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { alsoDeleted, inBatches, planBatch, seenVersions, type BatchAction } from './batch';
import { CategoryList } from './FilterMenu';
import { shortDate, toggleId, UNCATEGORIZED } from './filters';
import { isTransfer, netOf, type Meta, type Names, type Tx } from './model';

export type BatchMode = 'category' | 'tags' | 'date' | 'delete';
const PREVIEW = 5;
const written = (count: number) => count.toLocaleString('zh-TW');

/** 批次修改。先說會改幾筆、略過幾筆、前幾筆會變成什麼，按下最後的按鈕才送出。 */
export default function BatchDialog({ mode, rows, meta, nameOf, today, isCurrent, onClose, onDone }: {
  mode: BatchMode; rows: Tx[]; meta: Meta; nameOf: (tx: Tx) => Names; today: string; onClose: () => void;
  /** 這幾筆是不是還是目前選取的那幾筆。 */
  isCurrent: (rows: readonly Tx[]) => boolean;
  /** left 是還沒改到的，全部完成時是空的。 */
  onDone: (left: Tx[]) => void;
}) {
  const { t } = useT();
  const show = useToast();
  const [categoryId, setCategoryId] = useState('');
  const [date, setDate] = useState(today);
  const [tagIds, setTagIds] = useState<string[]>([]);
  const [removing, setRemoving] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  // 視窗開著時清單重讀，選取可能變少或金額改變。數字會跟著換，也要說一聲。
  const [opened] = useState({ count: rows.length, net: netOf(rows) });
  const moved = opened.count !== rows.length || opened.net !== netOf(rows);

  const category = meta.categories.find(({ id }) => id === categoryId);
  const action: BatchAction = mode === 'tags' ? (removing ? 'removeTags' : 'addTags') : mode;
  const plan = planBatch(rows, action, category);
  const count = mode === 'delete' ? rows.length + alsoDeleted(rows) : plan.targets.length;
  const ready = count > 0 && (mode === 'delete' || (mode === 'category' && categoryId) || (mode === 'date' && isCalendarIsoDate(date)) || (mode === 'tags' && tagIds.length > 0));
  // 收入和支出都有時，兩邊的分類都要能選；選了之後另一種會略過。
  const kinds = new Set(rows.map((tx) => tx.type));
  const kind = kinds.has('income') === kinds.has('expense') ? undefined : kinds.has('income') ? 'income' : 'expense';

  async function send() {
    if (busy || !ready) return;
    if (!isCurrent(rows)) { onClose(); return; }
    setBusy(true);
    setError('');
    let done = 0;
    let skipped = 0;
    let failure = '';
    let outdated = false;
    let unsure = false;
    // 前面幾批可能已經改好。後面失敗時照實說改了幾筆，沒改到的留著選取，可以再按一次。
    for (const batch of inBatches(plan.targets)) {
      const ids = batch.map((tx) => tx.id);
      try {
        const result = mode === 'delete' ? await apiPost('/api/transactions/batch-delete', { ids, expected_updated_at: seenVersions(batch) })
          : mode === 'tags' ? await apiPost('/api/transactions/batch-tags', { ids, tagIds, action: removing ? 'remove' : 'add' })
            : await apiPost('/api/transactions/batch-update', { ids, expected_updated_at: seenVersions(batch), patch: mode === 'date' ? { date } : { categoryId: categoryId === UNCATEGORIZED ? null : categoryId } });
        done += ids.length;
        skipped += result?.skippedIds?.length ?? 0;
      } catch (reason) {
        // 有一筆在別處改過或刪掉了，伺服器整批都不會做。重讀清單，看過新的內容再決定。
        outdated = reason instanceof ApiResponseError && ['NotFound', 'OptimisticLockConflict'].includes(reason.code);
        unsure = isUncertain(reason);
        failure = outdated ? t(done > 0 ? 'ui.tx.batch.elsewhere' : 'ui.tx.batch.outdated') : unsure ? t('ui.tx.batch.unsure') : (reason as Error).message;
        break;
      }
    }
    setBusy(false);
    if (done > 0 || outdated || unsure) notifyDataChanged('transactions');
    if (failure && done === 0) { setError(failure); return; }
    if (failure) {
      show(t('ui.tx.batch.partly', { done, left: plan.targets.length - done, reason: failure }), 'error');
      onDone(plan.targets.slice(done));
      return;
    }
    const left = skipped + plan.skippedFees + plan.skippedKind + plan.skippedTransfers;
    show(t(mode === 'delete' ? 'ui.tx.batch.deleted' : left ? 'ui.tx.batch.changedSkipped' : 'ui.tx.batch.changed', { count: written(mode === 'delete' ? count : done - skipped), skipped: written(left) }), 'success');
    onDone([]);
  }

  const notes = [
    moved && t('ui.tx.batch.moved'),
    plan.skippedTransfers > 0 && t('ui.tx.batch.skipTransfers', { count: plan.skippedTransfers }),
    plan.skippedFees > 0 && t('ui.tx.batch.skipFees', { count: plan.skippedFees }),
    plan.skippedKind > 0 && t(category?.type === 'income' ? 'ui.tx.batch.skipExpense' : 'ui.tx.batch.skipIncome', { count: plan.skippedKind }),
    (mode === 'date' || mode === 'category') && plan.targets.some((tx) => tx.linkedId && !isTransfer(tx)) && t('ui.tx.batch.feesFollow'),
    mode === 'date' && plan.targets.some(isTransfer) && t('ui.tx.batch.pairDates'),
    mode === 'delete' && rows.some(isTransfer) && t('ui.tx.batch.pairDeleted'),
    mode === 'delete' && alsoDeleted(rows) > 0 && t('ui.tx.batch.alsoDeleted', { count: alsoDeleted(rows) }),
    mode === 'delete' && rows.some((tx) => tx.attachmentCount) && t('ui.tx.batch.photosToo'),
    mode === 'delete' && rows.some((tx) => tx.linkedInvoice) && t('ui.tx.del.invoiceStays'),
  ].filter(Boolean);

  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent className="tx-dialog sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{t(`ui.tx.batch.title.${mode}`, { count: written(mode === 'delete' ? count : rows.length) })}</DialogTitle>
          <DialogDescription>
            {mode === 'delete'
              ? <>{t('ui.tx.batch.deleteBody', { count: written(rows.length) })} <Money value={netOf(rows)} sign="always" className="font-semibold text-text" /></>
              : t(`ui.tx.batch.hint.${mode}`)}
          </DialogDescription>
        </DialogHeader>

        {mode === 'category' && (
          <div className="tx-dialog-list">
            <CategoryList mode="assign" kind={kind} categories={meta.categories} value={categoryId} onPick={setCategoryId} extra={[{ id: UNCATEGORIZED, name: t('ui.tx.uncategorized') }]} />
          </div>
        )}
        {mode === 'date' && <Field type="date" label={t('ui.tx.batch.newDate')} value={date} onChange={(event) => setDate(event.target.value)} />}
        {mode === 'tags' && (
          <div className="space-y-3">
            <Segmented
              label={t('ui.tx.batch.tagAction')} value={removing ? 'remove' : 'add'} onChange={(next) => { setRemoving(next === 'remove'); setTagIds([]); }}
              options={[{ value: 'add', label: t('ui.tx.batch.add') }, { value: 'remove', label: t('ui.tx.batch.remove') }]}
            />
            <div className="flex flex-wrap gap-2">
              {meta.tags.filter((tag) => removing || tag.isActive).map((tag) => (
                <Chip key={tag.id} selected={tagIds.includes(tag.id)} onClick={() => setTagIds(toggleId(tagIds, tag.id))}>{tag.name}</Chip>
              ))}
              {meta.tags.length === 0 && <p className="type-body text-text2">{t('ui.tx.noTags')}</p>}
            </div>
          </div>
        )}

        {(notes.length > 0 || (ready && (mode === 'category' || mode === 'date'))) && (
          <div className="tx-preview" aria-live="polite">
            {ready && mode === 'category' && <Preview rows={plan.targets} nameOf={nameOf} from={(tx) => nameOf(tx).category} to={category?.name ?? t('ui.tx.uncategorized')} />}
            {ready && mode === 'date' && <Preview rows={plan.targets} nameOf={nameOf} from={(tx) => shortDate(tx.date, today)} to={shortDate(date, today)} />}
            {notes.map((note) => <p key={String(note)}>{note}</p>)}
          </div>
        )}
        {error && <p role="alert" className="type-body font-medium text-danger">{error}</p>}
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{t('common.cancel')}</Button>
          <Button type="button" variant={mode === 'delete' ? 'danger' : 'default'} loading={busy} disabled={!ready} onClick={send}>{t(mode === 'delete' ? 'ui.tx.batch.doDelete' : 'ui.tx.batch.apply', { count: written(count) })}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

/** 前幾筆會變成什麼。本來就一樣的不用列。 */
function Preview({ rows, nameOf, from, to }: { rows: Tx[]; nameOf: (tx: Tx) => Names; from: (tx: Tx) => string; to: string }) {
  const { t } = useT();
  const shown = rows.filter((tx) => from(tx) !== to).slice(0, PREVIEW);
  return (
    <ul>
      {shown.map((tx) => (
        <li key={tx.id}>
          <span className="min-w-0 flex-1 truncate">{nameOf(tx).title}</span>
          <span className="shrink-0">{from(tx)}</span><ArrowRight aria-label={t('ui.tx.batch.becomes')} className="size-3.5 shrink-0" /><b className="shrink-0">{to}</b>
        </li>
      ))}
      {rows.length > shown.length && <li>{t('ui.tx.batch.andMore', { count: written(rows.length - shown.length) })}</li>}
    </ul>
  );
}
