'use client';

import { useEffect, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { apiGet, apiPost, notifyDataChanged } from '@/lib/clientApi';

/** 讀一份只給這個對話框用的資料。 */
function useOnce<T>(url: string) {
  const { t } = useT();
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState('');
  useEffect(() => {
    let active = true;
    apiGet(url).then((next: T) => { if (active) setData(next); }, (reason: Error) => { if (active) setError(reason instanceof TypeError ? t('ui.tx.noConnection') : reason.message); });
    return () => { active = false; };
  }, [url, t]);
  return { data, error };
}

function Frame({ title, hint, error, children, footer, onClose, className }: { title: string; hint?: string; error?: string; children?: ReactNode; footer?: ReactNode; onClose: () => void; className?: string }) {
  const { t } = useT();
  return (
    <Dialog open onOpenChange={(open) => { if (!open) onClose(); }}>
      <DialogContent className={`tx-dialog ${className ?? ''}`}>
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          {hint && <DialogDescription>{hint}</DialogDescription>}
        </DialogHeader>
        {children}
        {error && <p role="alert" className="type-body font-medium text-danger">{error}</p>}
        <DialogFooter>
          <Button type="button" variant="outline" onClick={onClose}>{t(footer ? 'common.cancel' : 'common.close')}</Button>
          {footer}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

/** 還原 AI 做的修改，兩種都不能再復原。 */
function useRestore(url: string, onClose: () => void) {
  const { t } = useT();
  const show = useToast();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const restore = async (body?: unknown) => {
    setBusy(true);
    setError('');
    try {
      await apiPost(url, body);
      show(t('ui.tx.detail.restored'), 'success');
      onClose();
      notifyDataChanged('transactions');
    } catch (reason) {
      setError(reason instanceof TypeError ? t('ui.tx.noConnection') : (reason as Error).message);
      setBusy(false);
    }
  };
  return { busy, error, restore };
}

export function RestoreCreatedDialog({ id, title, onClose }: { id: string; title: string; onClose: () => void }) {
  const { t } = useT();
  const { busy, error, restore } = useRestore(`/api/transactions/${id}/restore-ai-created`, onClose);
  return (
    <Frame
      title={t('ui.tx.detail.restoreCreatedTitle', { name: title })} hint={t('ui.tx.detail.restoreCreatedBody')} error={error} onClose={onClose}
      footer={<Button type="button" variant="danger" loading={busy} onClick={() => restore()}>{t('ui.tx.detail.restoreCreatedDo')}</Button>}
    />
  );
}

export function RestoreNoteDialog({ id, onClose }: { id: string; onClose: () => void }) {
  const { t } = useT();
  const url = `/api/transactions/${id}/restore-ai-note`;
  const preview = useOnce<{ restorable: boolean; preAiNote: string | null; currentNote: string; updatedAt: number }>(url);
  const { busy, error, restore } = useRestore(url, onClose);
  return (
    <Frame
      title={t('features.transactions.restoreNoteTitle')} hint={t('ui.tx.detail.restoreNoteBody')} error={error || preview.error} onClose={onClose}
      footer={<Button type="button" loading={busy} disabled={!preview.data?.restorable} onClick={() => restore({ expectedUpdatedAt: preview.data?.updatedAt })}>{t('ui.tx.detail.restoreNoteDo')}</Button>}
    >
      {preview.data ? (
        <dl className="tx-compare">
          <div><dt>{t('features.transactions.restoreNoteCurrentLabel')}</dt><dd>{preview.data.currentNote || '—'}</dd></div>
          <div><dt>{t('features.transactions.restoreNotePreviewLabel')}</dt><dd>{preview.data.preAiNote || '—'}</dd></div>
        </dl>
      ) : !preview.error && <Loading><Skeleton className="h-24 w-full" /></Loading>}
    </Frame>
  );
}

type Repayment = {
  date: string; totalAmount: number; stale: boolean; fromAccount?: { name: string; currency: string };
  allocations: { cardId: string; cardName: string; cardCurrency?: string; amount: number; amountInCardCurrency: number; status: 'intact' | 'modified' | 'deleted' }[];
};

/** 一次還多張卡時，這筆錢分給了哪幾張。 */
export function RepaymentDialog({ id, onClose }: { id: string; onClose: () => void }) {
  const { t } = useT();
  const { data, error } = useOnce<Repayment>(`/api/credit-card-repayment-summaries/${id}`);
  const status = { intact: 'Intact', modified: 'Modified', deleted: 'Deleted' };
  return (
    <Frame title={t('features.transactions.repaymentSummaryTitle')} error={error} onClose={onClose} className="sm:max-w-md">
      {data ? (
        <div className="tx-repayment">
          {data.stale && <p className="rounded-control bg-warn-soft px-3 py-2 text-warn">{t('features.transactions.repaymentSummaryStale')}</p>}
          <p>{data.date} · {data.fromAccount?.name}</p>
          <ul>
            {data.allocations.map((card) => (
              <li key={card.cardId}>
                <span className="min-w-0 flex-1">
                  <b>{card.cardName}</b>
                  {card.status !== 'intact' && <small>{t(`features.transactions.repaymentSummaryStatus${status[card.status]}`)}</small>}
                </span>
                <span className="text-end">
                  <Money value={card.amount} currency={data.fromAccount?.currency} />
                  {card.amountInCardCurrency !== card.amount && <small><Money value={card.amountInCardCurrency} currency={card.cardCurrency} /></small>}
                </span>
              </li>
            ))}
            <li className="is-total"><b className="flex-1">{t('features.transactions.repaymentSummaryTotal')}</b><Money value={data.totalAmount} currency={data.fromAccount?.currency} /></li>
          </ul>
        </div>
      ) : !error && <Loading className="space-y-2"><Skeleton className="h-5 w-40" /><Skeleton className="h-20 w-full" /></Loading>}
    </Frame>
  );
}
