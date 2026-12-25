'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { Button, buttonVariants } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Money } from '@/components/ui/Money';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { debtOf, isCard, type Account } from '../model';
import { isConflict, isGone, isUncertain, transactionsOf, write } from '../save';
import { useWords } from '../words';

/** 刪除前寫清楚是哪個帳戶、多少錢、會影響什麼。還有交易的帳戶伺服器不給刪，先說明，不要按了才被拒絕。 */
export function DeleteAccount({ account, accounts, onClose, onDeleted }: { account: Account; accounts: Account[]; onClose: () => void; onDeleted: () => void }) {
  const { t, kindName, reason } = useWords();
  const show = useToast();
  const [ledgerId] = useState(getActiveLedgerId);
  const [used, setUsed] = useState<number | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const card = isCard(account);
  const cards = accounts.filter((other) => other.linkedBankId === account.id).length;

  useEffect(() => {
    let active = true;
    transactionsOf(account.id).then((count) => { if (active) setUsed(count); }, () => { if (active) setUsed(0); });
    return () => { active = false; };
  }, [account.id]);

  async function remove() {
    setBusy(true);
    setError('');
    try {
      await write('DELETE', `/api/accounts/${encodeURIComponent(account.id)}`, { expectedUpdatedAt: account.updatedAt }, ledgerId, (reply) => reply?.ok === true)
        // 上一次沒收到回應、其實已經刪掉的，也算刪好了。
        .catch((failure) => { if (!isGone(failure)) throw failure; });
      show(t('ui.accounts.del.done', { name: account.name }), 'success');
      onDeleted();
      notifyDataChanged('accounts');
    } catch (failure) {
      if (failure instanceof ApiResponseError && failure.code === 'AccountInUse') setUsed(Number(/\d+/.exec(failure.message)?.[0]) || 1);
      else setError(isConflict(failure) ? t('ui.accounts.del.outdated') : isUncertain(failure) ? t('ui.accounts.del.unsure') : reason(failure));
      if (isConflict(failure) || isUncertain(failure)) notifyDataChanged('accounts');
      setBusy(false);
    }
  }

  const blocked = !!used;
  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent className="acct-dialog">
        <DialogHeader>
          <DialogTitle>{t(blocked ? 'ui.accounts.del.blocked' : 'ui.accounts.del.title')}</DialogTitle>
          <DialogDescription>{blocked ? t(card ? 'ui.accounts.del.usedCard' : 'ui.accounts.del.used', { count: used }) : t(used === null ? 'ui.accounts.del.checking' : 'ui.accounts.del.body')}</DialogDescription>
        </DialogHeader>
        <div className="acct-item">
          <p className="min-w-0 flex-1"><b className="type-row block font-semibold [overflow-wrap:anywhere]">{account.name}</b><span className="type-sub text-text2">{kindName(account.category)}{card && debtOf(account) > 0 && ` · ${t('ui.accounts.owed')}`}</span></p>
          <Money value={card ? Math.abs(account.balance) : account.balance} currency={account.currency} className="type-amount-row" />
        </div>
        {!blocked && cards > 0 && <p className="type-body text-text2">{t('ui.accounts.del.unlink', { count: cards })}</p>}
        {error && <p role="alert" className="acct-error">{error}</p>}
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{t(blocked ? 'common.close' : 'common.cancel')}</Button>
          {blocked
            ? <Link href={`/finance/transactions?accountId=${encodeURIComponent(account.id)}`} className={buttonVariants({ variant: 'outline' })}>{t('ui.accounts.del.see')}</Link>
            : <Button type="button" variant="danger" loading={busy} disabled={used === null} onClick={remove}>{t('ui.tx.del.confirm')}</Button>}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
