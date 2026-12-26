'use client';

import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { apiFetch } from '@/lib/clientApi';
import { withStepUp } from '@/lib/reauthClient';
import { downloadBundle } from '../../data-transfer/bundle';
import { Note } from '../../data-transfer/Note';
import { StepUpError } from '../../settings/Reauth';
import { useAct } from '../../settings/shared/act';
import { ledgerUrl, type Ledger } from './model';

/** 這本帳有幾筆交易。讀不到時是 null，畫面改說「所有交易」，不猜。 */
const countTransactions = (id: string): Promise<number | null> => apiFetch('/api/transactions?pageSize=1&mergeTransfers=1', { headers: { 'x-ledger-id': id } })
  .then(({ total }) => (typeof total === 'number' ? total : null), () => null);

/** 刪除共用帳本：先說會少掉什麼、可以先匯出，輸入帳本名稱以後才送出，伺服器還會再確認一次身分。 */
export function DeleteLedger({ ledger, active, onDeleted, onUnsure }: { ledger: Ledger; active: boolean; onDeleted: () => void; onUnsure: () => void }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string | number>) => t(`ui.ledgers.delete.${key}`, vars);
  const toast = useToast();
  const [open, setOpen] = useState(false);
  const [typed, setTyped] = useState('');
  const [count, setCount] = useState<number | null>(null);
  // 匯出的檔案少了照片，或大到補不回去。刪除以前一定要知道。
  const [warn, setWarn] = useState('');
  const removing = useAct(onUnsure), saving = useAct();
  const box = useRef<HTMLDivElement>(null);
  const busy = removing.busy || saving.busy;

  const show = () => {
    setTyped('');
    setCount(null);
    setWarn('');
    removing.clear();
    saving.clear();
    setOpen(true);
    void countTransactions(ledger.id).then(setCount);
  };
  const save = () => { setWarn(''); return saving.run(async () => setWarn(await downloadBundle(t, ledger.id)), tl('exportFailed')); };
  const remove = async () => {
    const done = await removing.run(() => withStepUp((proof) => fetch(ledgerUrl(ledger.id), {
      method: 'DELETE', credentials: 'include', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ confirmName: typed.trim(), ...proof }),
    })), tl('unsure'));
    if (!done) return;
    toast(tl('done', { name: ledger.name }), 'success');
    setOpen(false);
    onDeleted();
  };

  return (
    <>
      <Button type="button" variant="destructive" className="justify-self-start" onClick={show}>{tl('open')}</Button>
      <Dialog open={open} onOpenChange={(next) => { if (!next && !busy) setOpen(false); }}>
        <DialogContent className="sm:max-w-md" initialFocus={box}>
          <div ref={box} tabIndex={-1} className="outline-none">
            <DialogHeader>
              <DialogTitle className="[overflow-wrap:anywhere]">{tl('title', { name: ledger.name })}</DialogTitle>
              <DialogDescription>{tl('body')}</DialogDescription>
            </DialogHeader>
          </div>
          <ul className="type-body grid list-disc gap-1 ps-[1.125rem] text-text2">
            <li>{count === null ? tl('allTransactions') : count === 0 ? tl('noTransactions') : tl('transactions', { count: count.toLocaleString() })}</li>
            <li>{tl('others')}</li>
            {active && <li>{t('ui.ledgers.leaveBack')}</li>}
          </ul>
          <div className="grid gap-2">
            <Button type="button" variant="outline" className="justify-self-start" loading={saving.busy} disabled={removing.busy} onClick={save}>{tl('export')}</Button>
            <StepUpError flush error={saving.error} />
            {warn && <Note tone="warn" role="status">{warn}</Note>}
          </div>
          <form id="delete-ledger" noValidate onSubmit={(event) => { event.preventDefault(); if (!busy && typed.trim() === ledger.name.trim()) void remove(); }}>
            <Field label={<span className="[overflow-wrap:anywhere]">{tl('confirm', { name: ledger.name })}</span>} hint={tl('confirmHint')} value={typed} autoComplete="off" disabled={busy} onChange={(event) => setTyped(event.target.value)} />
          </form>
          <StepUpError flush error={removing.error} returnTo="/settings/ledgers" />
          <DialogFooter>
            <Button type="button" variant="outline" disabled={busy} onClick={() => setOpen(false)}>{t('common.cancel')}</Button>
            <Button type="submit" form="delete-ledger" variant="danger" loading={removing.busy} disabled={saving.busy || typed.trim() !== ledger.name.trim()}>{tl('forever')}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
