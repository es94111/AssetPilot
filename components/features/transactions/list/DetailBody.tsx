'use client';

import { Popover } from '@base-ui/react/popover';
import { ArrowRightLeft, ChevronRight, Plus, RotateCcw } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { DateHeader } from '@/components/ui/DateHeader';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import { apiPost, notifyDataChanged } from '@/lib/clientApi';
import { CategoryList, MenuItem, MenuPopup } from './FilterMenu';
import { UNCATEGORIZED } from './filters';
import InvoiceReceipt from './InvoiceReceipt';
import { Labels } from './marks';
import { isForeign, isTransfer, moneyKind, type Meta, type Names, type Tx } from './model';
import PhotoStrip from './PhotoStrip';
import { RepaymentDialog, RestoreCreatedDialog, RestoreNoteDialog } from './RestoreDialogs';

export default function DetailBody({ tx, meta, nameOf, today, canWrite, onEdit, onOpen }: {
  tx: Tx; meta: Meta | null; nameOf: (tx: Tx) => Names; today: string; canWrite: boolean; onEdit: () => void; onOpen: (id: string) => void;
}) {
  const { t } = useT();
  const { ledgers, activeId } = useActiveLedger();
  const [dialog, setDialog] = useState<'repayment' | 'created' | 'note' | null>(null);
  const names = nameOf(tx);
  const transfer = isTransfer(tx);
  const locked = transfer || !!tx.isFxFee;
  const foreign = isForeign(tx);
  // 發票只屬於個人帳本，共用帳本查不到。
  const personal = ledgers.find(({ id }) => id === activeId)?.isPersonal ?? false;
  const shownCategory = names.parent ? `${names.parent} › ${names.category}` : names.category;

  return (
    <div className="tx-detail">
      <div className="tx-detail-head">
        <h3>{names.title}</h3>
        <Money value={tx.amount} kind={moneyKind(tx)} fit className="tx-detail-amount" />
        {foreign && <Money value={tx.originalAmount} currency={tx.currency} kind={moneyKind(tx)} className="type-body text-text2" />}
        <div className="tx-detail-when">
          <DateHeader date={tx.date} today={today} level={4} className="tx-detail-date" />
          <Labels tx={tx} today={today} tags={false} />
        </div>
      </div>

      <div className="tx-fields">
        {!transfer && <CategoryField tx={tx} meta={meta} name={shownCategory} editable={canWrite && !tx.isFxFee} />}
        {names.sides ? (
          <>
            <FieldRow label={t('ui.tx.transferOut')} value={names.sides.from} />
            <FieldRow label={t('ui.tx.transferIn')} value={names.sides.to} />
            {tx.note?.trim() && <FieldRow label={t('ui.tx.note')} value={tx.note.trim()} />}
          </>
        ) : <FieldRow label={t('ui.tx.account')} value={names.account} onEdit={canWrite && !locked ? onEdit : undefined} />}
        {/* 有備註時它就是最上面的標題，不必再寫一次。 */}
        {!tx.note?.trim() && canWrite && !locked && <FieldRow label={t('ui.tx.note')} value={<span className="font-normal text-text3">{t('ui.tx.detail.addNote')}</span>} onEdit={onEdit} />}
        {!transfer && <TagField tx={tx} meta={meta} editable={canWrite} />}
        {foreign && Number(tx.fxRate) > 0 && <FieldRow label={t('ui.tx.detail.rate')} value={`1 ${tx.currency} = ${Number(tx.fxRate)} TWD`} />}
        {!tx.isFxFee && Number(tx.fxFee) > 0 && <FieldRow label={t('ui.tx.detail.fxFee')} value={<Money value={tx.fxFee} kind="expense" />} />}
        {tx.sourceRecurringName && <FieldRow label={t('ui.tx.detail.source')} value={t('ui.tx.detail.fromRecurring', { name: tx.sourceRecurringName })} />}
        {tx.excludeFromStats && <FieldRow label={t('ui.tx.detail.stats')} value={t('ui.tx.detail.notCounted')} />}
      </div>

      {(locked || tx.repaymentSummaryId || tx.aiCreated || tx.noteAiModified) && (
        <div className="tx-detail-notes">
          {tx.isFxFee && <p>{t('ui.tx.detail.feeLocked')}</p>}
          {transfer && canWrite && <p>{t('ui.tx.detail.transferLocked')}</p>}
          {tx.isFxFee && tx.linkedId && <Button type="button" variant="outline" onClick={() => onOpen(tx.linkedId!)}><ArrowRightLeft strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.detail.mainOfFee')}</Button>}
          {tx.repaymentSummaryId && <Button type="button" variant="outline" onClick={() => setDialog('repayment')}>{t('features.transactions.viewRepaymentAllocation')}</Button>}
          {canWrite && tx.aiCreated && <Button type="button" variant="outline" onClick={() => setDialog('created')}><RotateCcw strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.detail.restoreCreated')}</Button>}
          {canWrite && tx.noteAiModified && <Button type="button" variant="outline" onClick={() => setDialog('note')}><RotateCcw strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.detail.restoreNote')}</Button>}
        </div>
      )}

      {personal && tx.type === 'expense' && !tx.isFxFee && <InvoiceReceipt key={tx.linkedInvoice?.id ?? ''} tx={tx} categories={meta?.categories ?? []} canWrite={canWrite} />}
      {!transfer && <PhotoStrip tx={tx} canWrite={canWrite} />}

      <Presence>{dialog === 'repayment' && <RepaymentDialog id={tx.repaymentSummaryId!} onClose={() => setDialog(null)} />}</Presence>
      <Presence>{dialog === 'created' && <RestoreCreatedDialog id={tx.id} title={names.title} onClose={() => setDialog(null)} />}</Presence>
      <Presence>{dialog === 'note' && <RestoreNoteDialog id={tx.id} onClose={() => setDialog(null)} />}</Presence>
    </div>
  );
}

function FieldRow({ label, value, onEdit }: { label: string; value: ReactNode; onEdit?: () => void }) {
  const content = <><span className="tx-field-name">{label}</span><span className="tx-field-value">{value}</span></>;
  if (!onEdit) return <div className="tx-field">{content}</div>;
  return <button type="button" className="tx-field" onClick={onEdit}>{content}<ChevronRight aria-hidden="true" className="size-4 text-text3" /></button>;
}

/** 就地改分類。只送分類，匯率、手續費與其他內容都不動。 */
function CategoryField({ tx, meta, name, editable }: { tx: Tx; meta: Meta | null; name: string; editable: boolean }) {
  const { t } = useT();
  const show = useToast();
  const [open, setOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  if (!editable || !meta) return <FieldRow label={t('ui.tx.category')} value={name} />;

  async function pick(categoryId: string) {
    setOpen(false);
    const next = categoryId === UNCATEGORIZED ? null : categoryId;
    if (next === (tx.categoryId || null)) return;
    setSaving(true);
    try {
      await apiPost('/api/transactions/batch-update', { ids: [tx.id], patch: { categoryId: next }, ...(tx.updatedAt && { expected_updated_at: { [tx.id]: tx.updatedAt } }) });
      const chosen = meta!.categories.find(({ id }) => id === next)?.name ?? t('ui.tx.uncategorized');
      show(t('ui.tx.detail.categoryChanged', { name: chosen }), 'success');
      notifyDataChanged('transactions');
    } catch (error) {
      show(error instanceof TypeError ? t('ui.tx.noConnection') : (error as Error).message, 'error');
    }
    setSaving(false);
  }

  return (
    <Popover.Root open={open} onOpenChange={setOpen}>
      <Popover.Trigger className="tx-field" disabled={saving} aria-busy={saving || undefined}>
        <span className="tx-field-name">{t('ui.tx.category')}</span><span className="tx-field-value">{name}</span><ChevronRight aria-hidden="true" className="size-4 text-text3" />
      </Popover.Trigger>
      <MenuPopup label={t('ui.tx.detail.changeCategory')} align="end">
        <CategoryList mode="assign" kind={tx.type === 'income' ? 'income' : 'expense'} categories={meta.categories} value={tx.categoryId || UNCATEGORIZED} onPick={pick} extra={[{ id: UNCATEGORIZED, name: t('ui.tx.uncategorized') }]} />
      </MenuPopup>
    </Popover.Root>
  );
}

function TagField({ tx, meta, editable }: { tx: Tx; meta: Meta | null; editable: boolean }) {
  const { t } = useT();
  const show = useToast();
  const [busy, setBusy] = useState(false);
  const chosen = tx.tags ?? [];
  // 停用的標籤不能再加，已經掛著的可以拿掉。
  const options = [...chosen, ...(meta?.tags ?? []).filter((tag) => tag.isActive && !chosen.some(({ id }) => id === tag.id))].sort((a, b) => a.name.localeCompare(b.name, 'zh-TW'));

  async function toggle(id: string, on: boolean) {
    if (busy) return;
    setBusy(true);
    try {
      await apiPost('/api/transactions/batch-tags', { ids: [tx.id], tagIds: [id], action: on ? 'add' : 'remove' });
      notifyDataChanged('transactions');
    } catch (error) {
      show(error instanceof TypeError ? t('ui.tx.noConnection') : (error as Error).message, 'error');
    }
    setBusy(false);
  }

  if (!editable && chosen.length === 0) return null;
  const tags = chosen.map((tag) => <span key={tag.id} className="tx-tag">{tag.name}</span>);
  if (!editable) return <FieldRow label={t('ui.tx.tag')} value={<span className="flex flex-wrap gap-1.5">{tags}</span>} />;
  return (
    <Popover.Root>
      <Popover.Trigger className="tx-field" aria-busy={busy || undefined}>
        <span className="tx-field-name">{t('ui.tx.tag')}</span>
        <span className="tx-field-value flex flex-wrap gap-1.5">{tags.length ? tags : <span className="font-normal text-text3">{t('ui.tx.detail.addTag')}</span>}</span>
        <Plus aria-hidden="true" className="size-4 text-text3" />
      </Popover.Trigger>
      <MenuPopup label={t('ui.tx.tag')} align="end">
        {options.map((tag) => {
          const on = chosen.some(({ id }) => id === tag.id);
          return <MenuItem key={tag.id} selected={on} onPick={() => toggle(tag.id, !on)}>{tag.name}</MenuItem>;
        })}
        {options.length === 0 && <p className="type-body px-3 py-4 text-text2">{t('ui.tx.noTags')}</p>}
      </MenuPopup>
    </Popover.Root>
  );
}
