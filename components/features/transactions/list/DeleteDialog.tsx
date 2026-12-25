'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Money } from '@/components/ui/Money';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, apiPost, isUncertain, notifyDataChanged } from '@/lib/clientApi';
import { seenVersions } from './batch';
import { shortDate } from './filters';
import { isTransfer, moneyKind, type Names, type Tx } from './model';

/** 刪除前說清楚是哪一筆、多少錢、還會一起刪掉什麼。伺服器沒有復原，所以也要講明。 */
export default function DeleteDialog({ tx, names, today, onClose, onDeleted }: { tx: Tx; names: Names; today: string; onClose: () => void; onDeleted: () => void }) {
  const { t } = useT();
  const show = useToast();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const effects = [
    isTransfer(tx) && tx.linkedId && t('ui.tx.del.bothSides'),
    tx.isFxFee && t('ui.tx.del.mainToo'),
    !isTransfer(tx) && !tx.isFxFee && tx.linkedId && t('ui.tx.del.feeToo'),
    !!tx.attachmentCount && t('ui.tx.del.photos', { count: tx.attachmentCount }),
    tx.linkedInvoice && t('ui.tx.del.invoiceStays'),
  ].filter(Boolean);

  async function remove() {
    setBusy(true);
    setError('');
    try {
      // 帶上看到的版本：別處剛改過金額的話先不刪，免得刪掉的和這裡寫的不同。
      await apiPost('/api/transactions/batch-delete', { ids: [tx.id], expected_updated_at: seenVersions([tx]) });
      show(t('ui.tx.del.done', { name: names.title }), 'success');
      onDeleted();
      notifyDataChanged('transactions');
    } catch (reason) {
      const outdated = reason instanceof ApiResponseError && ['NotFound', 'OptimisticLockConflict'].includes(reason.code);
      const unsure = isUncertain(reason);
      // 沒收到回應時可能已經刪掉了，清單要重讀，不能一直留著。
      if (outdated || unsure) notifyDataChanged('transactions');
      setError(outdated ? t('ui.tx.del.outdated') : unsure ? t('ui.tx.del.unsure') : (reason as Error).message);
      setBusy(false);
    }
  }

  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent className="tx-dialog">
        <DialogHeader>
          <DialogTitle>{t('ui.tx.del.title')}</DialogTitle>
          <DialogDescription>{t('ui.tx.del.body')}</DialogDescription>
        </DialogHeader>
        <div className="tx-del-item">
          <p className="min-w-0 flex-1">
            <b className="type-row block font-semibold [overflow-wrap:anywhere]">{names.title}</b>
            <span className="type-sub text-text2">{[shortDate(tx.date, today), names.sides ? names.detail : names.account].filter(Boolean).join(' · ')}</span>
          </p>
          <Money value={tx.amount} kind={moneyKind(tx)} className="type-amount-row" />
        </div>
        {effects.length > 0 && <ul className="tx-effects">{effects.map((effect) => <li key={String(effect)}>{effect}</li>)}</ul>}
        {error && <p role="alert" className="type-body font-medium text-danger">{error}</p>}
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{t('common.cancel')}</Button>
          <Button type="button" variant="danger" loading={busy} onClick={remove}>{t('ui.tx.del.confirm')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
