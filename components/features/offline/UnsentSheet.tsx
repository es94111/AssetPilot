'use client';

import { RefreshCw } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Money } from '@/components/ui/Money';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { discardItem, getQueue, OFFLINE_QUEUE_EVENT, retryItem } from '@/lib/clientOfflineQueue';
import type { OfflineQueueItem } from '@/lib/offlineQueueCore';

const typeOf = ({ kind, payload }: OfflineQueueItem) => (kind === 'transfer' ? 'transfer' : payload.type === 'income' ? 'income' : 'expense');

/** 離線時記的、被伺服器拒絕的帳。只存在這台裝置，要修好原因再送，或刪掉。 */
export default function UnsentSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const { ledgers, activeId } = useActiveLedger();
  const [items, setItems] = useState<OfflineQueueItem[]>([]);
  const [removing, setRemoving] = useState<OfflineQueueItem | null>(null);
  const removed = useRef(0);

  useEffect(() => {
    if (!open) return;
    // 列出來過的，再送的時候也留著，又被拒絕時才看得到是哪一筆。
    const seen = new Set<string>();
    removed.current = 0;
    const read = () => {
      const left = getQueue().filter(({ id, status }) => status === 'failed' || seen.has(id));
      for (const { id } of left) seen.add(id);
      setItems(left);
      if (left.length) return;
      if (seen.size > removed.current) show(t('ui.shell.unsent.sent'), 'success');
      onClose();
    };
    read();
    window.addEventListener(OFFLINE_QUEUE_EVENT, read);
    return () => window.removeEventListener(OFFLINE_QUEUE_EVENT, read);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- 只在打開時開始，onClose 每次都是新的函式
  }, [open]);

  const failed = items.filter(({ status }) => status === 'failed');

  const title = (item: OfflineQueueItem) => String(item.payload.note || '') || t(`ui.tx.type.${typeOf(item)}`);
  const amount = (item: OfflineQueueItem) => <Money value={Number(item.payload.amount)} currency={String(item.payload.currency || 'TWD')} kind={typeOf(item)} />;
  /** 日期，不是現在這本帳本的再寫帳本名稱。 */
  const detail = ({ payload, ledgerId }: OfflineQueueItem) => {
    const other = ledgerId && ledgerId !== activeId ? ledgers.find((ledger) => ledger.id === ledgerId) : null;
    return [String(payload.date || '').replaceAll('-', '/'), other && (other.isPersonal ? t('ledger.personal') : other.name)].filter(Boolean).join(' · ');
  };

  return (
    <>
      <Sheet
        open={open} onOpenChange={(next) => { if (!next) onClose(); }} title={t('ui.shell.unsent.title')} description={t('ui.shell.unsent.description')}
        footer={failed.length > 1 && <Button type="button" onClick={() => failed.forEach(({ id }) => retryItem(id))}><RefreshCw aria-hidden="true" strokeWidth={1.75} />{t('ui.shell.unsent.retryAll')}</Button>}
      >
        <ul className="grid gap-3">
          {items.map((item) => (
            <li key={item.id} className="rounded-control border border-line p-4">
              <p className="flex flex-wrap items-baseline justify-between gap-x-3">
                <b className="type-row min-w-0 flex-1 basis-24 font-semibold [overflow-wrap:anywhere]">{title(item)}</b>
                <span className="type-amount-row ms-auto">{amount(item)}</span>
              </p>
              <p className="type-sub text-text2">{detail(item)}</p>
              {item.status === 'failed' ? (
                <>
                  <p className="type-body mt-2 rounded-control bg-warn-soft px-3 py-2">{item.lastError || t('ui.shell.unsent.noReason')}</p>
                  <div className="mt-3 flex flex-wrap justify-end gap-2">
                    <Button type="button" variant="ghost" className="text-danger hover:text-danger" onClick={() => setRemoving(item)}>{t('common.delete')}</Button>
                    <Button type="button" variant="outline" onClick={() => retryItem(item.id)}>{t('asyncState.retry')}</Button>
                  </div>
                </>
              ) : <p className="type-body mt-2 text-text2">{t(navigator.onLine === false ? 'ui.tx.queue.waiting' : 'ui.shell.unsent.trying')}</p>}
            </li>
          ))}
        </ul>
      </Sheet>
      <Dialog open={removing !== null} onOpenChange={(next) => { if (!next) setRemoving(null); }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{t('ui.shell.unsent.deleteTitle')}</DialogTitle>
            <DialogDescription>{t('ui.shell.unsent.deleteBody')}</DialogDescription>
          </DialogHeader>
          {removing && (
            <p className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 rounded-control bg-surface2 px-4 py-3 forced-colors:border">
              <span className="min-w-0 flex-1 basis-32"><b className="type-row block font-semibold [overflow-wrap:anywhere]">{title(removing)}</b><span className="type-sub text-text2">{detail(removing)}</span></span>
              <span className="type-amount-row ms-auto">{amount(removing)}</span>
            </p>
          )}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => setRemoving(null)}>{t('common.cancel')}</Button>
            <Button type="button" variant="danger" onClick={() => { removed.current += 1; discardItem(removing!.id); setRemoving(null); show(t('ui.shell.unsent.deleted'), 'success'); }}>{t('common.delete')}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
