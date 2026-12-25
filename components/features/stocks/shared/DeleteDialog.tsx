'use client';

import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { useRecordSave } from './useRecordSave';

/** 刪除前的確認：哪一筆、多少錢、會連帶刪掉什麼。伺服器沒有復原，所以也要講明。 */
export function DeleteDialog({ title, name, detail, amount, effects = [], done, run, onClose, onDeleted }: {
  title: string; name: ReactNode; detail?: ReactNode; amount?: ReactNode; effects?: readonly string[];
  /** 刪好之後的通知。 */
  done: string; run: () => Promise<unknown>; onClose: () => void; onDeleted: () => void;
}) {
  const { t } = useT();
  const show = useToast();
  const { save, change } = useRecordSave();
  const busy = save.state === 'saving';
  const remove = () => void change(async () => {
    try {
      return await run();
    } catch (error) {
      // 已經在別處刪掉，結果一樣。
      if (error instanceof ApiResponseError && error.status === 404) return { ok: true };
      throw error;
    }
  }, () => { show(done, 'success'); onDeleted(); });

  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          <DialogDescription>{t('ui.tx.del.body')}</DialogDescription>
        </DialogHeader>
        <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 rounded-control bg-surface2 px-4 py-3 forced-colors:border">
          <p className="min-w-0 flex-1 basis-32">
            <b className="type-row block font-semibold [overflow-wrap:anywhere]">{name}</b>
            {detail && <span className="type-sub text-text2">{detail}</span>}
          </p>
          {amount && <span className="type-amount-row ms-auto">{amount}</span>}
        </div>
        {effects.length > 0 && <ul className="type-body grid list-disc gap-1 ps-5">{effects.map((effect) => <li key={effect}>{effect}</li>)}</ul>}
        {save.message && <p role="alert" className="type-body font-medium text-danger">{save.message}</p>}
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{t('common.cancel')}</Button>
          <Button type="button" variant="danger" loading={busy} onClick={remove}>{t('common.delete')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
