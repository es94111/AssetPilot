'use client';

import { CloudAlert } from 'lucide-react';
import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Sheet } from '@/components/ui/Sheet';
import { useBackToClose } from '@/components/ui/useBackToClose';
import type { RecordSave } from './useRecordSave';

/**
 * 記買賣、記股利、股票資料共用的面板：存好的時候鎖住欄位、不確定有沒有存好時的說明、
 * 沒存就關掉前先問。要用的時候才放進畫面，拿掉就是關閉。
 */
export function FormSheet({ title, description, save, dirty, saveLabel, extra, onSubmit, onClose, children }: {
  title: ReactNode; description?: ReactNode; save: RecordSave;
  /** 有改過內容，關掉前要問。 */
  dirty: boolean;
  saveLabel?: string;
  /** 底部左邊，例如「刪除」。 */
  extra?: ReactNode;
  onSubmit: () => void; onClose: () => void; children: ReactNode;
}) {
  const { t } = useT();
  const id = useId();
  const [asking, setAsking] = useState(false);
  const [again, setAgain] = useState(false);
  const own = useRef<string | undefined>(undefined);
  const locked = save.state !== 'idle';

  // 記下自己那一筆瀏覽紀錄。按「返回」要關、但使用者選擇繼續填的時候，要再放一筆，下次返回才不會離開頁面。
  useEffect(() => {
    const timer = setTimeout(() => { own.current = window.history.state?.uiSheet; }, 50);
    return () => clearTimeout(timer);
  }, []);
  const requestClose = () => {
    if (save.state === 'saving') return;
    if (dirty || save.state === 'unsure') setAsking(true);
    else onClose();
  };
  useBackToClose(again && !asking, requestClose);
  const keep = () => {
    setAsking(false);
    if (window.history.state?.uiSheet !== own.current) setAgain(true);
  };

  // 欄位填錯時，把游標帶到第一個有錯的欄位。
  const form = useRef<HTMLFormElement>(null);
  const submit = () => {
    onSubmit();
    requestAnimationFrame(() => form.current?.querySelector<HTMLElement>('[aria-invalid="true"]')?.focus());
  };

  return (
    <Sheet
      open onOpenChange={(open) => { if (!open) requestClose(); }} title={title} description={description} className="inv-form"
      footer={(
        <>
          {extra && <span className="me-auto contents tablet:block">{extra}</span>}
          <Button type="button" variant="outline" disabled={save.state === 'saving'} onClick={requestClose}>{t('common.cancel')}</Button>
          {save.state === 'unsure'
            ? <Button type="button" onClick={save.recheck}>{t('ui.invest.save.check')}</Button>
            : <Button type="submit" form={id} loading={save.state === 'saving'}>{saveLabel ?? t('ui.invest.save.save')}</Button>}
        </>
      )}
    >
      <form ref={form} id={id} noValidate onSubmit={(event) => { event.preventDefault(); if (!locked) submit(); }}>
        {/* 送出的內容就是畫面上的內容，存的時候不能改。 */}
        <fieldset disabled={locked} className="grid min-w-0 gap-4 border-0 p-0">{children}</fieldset>
        <div role="alert" className="empty:hidden">
          {save.message && (
            <p className={`type-body mt-4 flex gap-2 rounded-control px-3.5 py-3 forced-colors:border ${save.tone === 'warn' ? 'bg-warn-soft text-text' : 'bg-danger-soft font-medium text-danger'}`}>
              {save.tone === 'warn' && <CloudAlert aria-hidden="true" className="size-5 shrink-0 text-warn" />}
              <span className="min-w-0">{save.message}</span>
            </p>
          )}
        </div>
      </form>
      <Dialog open={asking} onOpenChange={(open) => { if (!open) keep(); }}>
        <DialogContent showCloseButton={false}>
          <DialogHeader>
            <DialogTitle>{t(save.state === 'unsure' ? 'ui.invest.save.leaveUnsure' : 'ui.add.discardTitle')}</DialogTitle>
          </DialogHeader>
          {save.state === 'unsure' && <p className="type-body text-text2">{t('ui.invest.save.leaveUnsureHint')}</p>}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={keep}>{t('ui.add.keepEditing')}</Button>
            <Button type="button" variant="danger" onClick={() => { setAsking(false); onClose(); }}>{t(save.state === 'unsure' ? 'ui.invest.save.leave' : 'ui.add.discard')}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Sheet>
  );
}
