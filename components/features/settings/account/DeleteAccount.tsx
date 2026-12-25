'use client';

import Link from 'next/link';
import { useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field } from '@/components/ui/Field';
import { withStepUp } from '@/lib/reauthClient';
import { Notice } from '../../plan/parts';
import { StepUpError } from '../Reauth';
import { useAct } from '../shared/act';

const same = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();

/** 刪除帳號：先說會少掉什麼、請人先備份，輸入信箱以後才送出，伺服器還會再確認一次身分。 */
export function DeleteAccount({ email }: { email: string }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.settings.leave.${key}`, vars);
  const [open, setOpen] = useState(false);
  const [typed, setTyped] = useState('');
  const [wrong, setWrong] = useState(false);
  const { busy, error, run, clear } = useAct();
  const box = useRef<HTMLDivElement>(null);
  const owned = useActiveLedger().ledgers.filter((ledger) => ledger.isShared && ledger.role === 'owner').map(({ name }) => name);
  const blocked = owned.length > 0;
  const show = () => { setTyped(''); setWrong(false); clear(); setOpen(true); };
  const remove = async () => {
    if (!same(typed, email)) return setWrong(true);
    const done = await run(() => withStepUp((proof) => fetch('/api/account/settings/delete', {
      method: 'DELETE', credentials: 'include', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ confirmEmail: typed.trim(), ...proof }),
    })), tl('unsure'));
    if (done) window.location.href = '/';
  };
  return (
    <div className="grid justify-items-start gap-2 border-t border-line pt-4">
      <p className="type-body text-text2">{tl('deleteHint')}</p>
      <Button type="button" variant="destructive" onClick={show}>{tl('delete')}</Button>
      <Dialog open={open} onOpenChange={(next) => { if (!next && !busy) setOpen(false); }}>
        <DialogContent className="sm:max-w-md" initialFocus={box}>
          <div ref={box} tabIndex={-1} className="outline-none">
            <DialogHeader>
              <DialogTitle>{tl('deleteTitle')}</DialogTitle>
              <DialogDescription>{tl('deleteBody')}</DialogDescription>
            </DialogHeader>
          </div>
          <ul className="type-body grid list-disc gap-1 ps-[1.125rem] text-text2">{['effectBooks', 'effectShared', 'effectTools'].map((key) => <li key={key}>{tl(key)}</li>)}</ul>
          {blocked
            ? <Notice action={<Link href="/settings/ledgers" className={buttonVariants({ variant: 'outline', size: 'sm' })}>{tl('ownsGo')}</Link>}>{tl('owns', { names: owned.join('」「') })}</Notice>
            : (
              <>
                <Link href="/settings/export" className={buttonVariants({ variant: 'outline', className: 'justify-self-start' })}>{tl('backup')}</Link>
                <form id="delete-account" noValidate onSubmit={(event) => { event.preventDefault(); if (!busy) void remove(); }}>
                  <Field type="email" label={<span className="[overflow-wrap:anywhere]">{tl('confirm', { email })}</span>} value={typed} autoComplete="off" disabled={busy} error={wrong ? tl('mismatch') : undefined} onChange={(event) => { setTyped(event.target.value); setWrong(false); }} />
                </form>
              </>
            )}
          <StepUpError flush error={error} />
          <DialogFooter>
            <Button type="button" variant="outline" disabled={busy} onClick={() => setOpen(false)}>{t('common.cancel')}</Button>
            {!blocked && <Button type="submit" form="delete-account" variant="danger" loading={busy}>{tl('forever')}</Button>}
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}
