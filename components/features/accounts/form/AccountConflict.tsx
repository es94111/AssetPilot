'use client';

import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import type { Account } from '../model';
import { useWords } from '../words';
import { valuesOf, type AccountValues } from './accountForm';

/** 這個帳戶在別的地方剛改過：並排寫出帳上現在的內容和你改的，由使用者選一個。關掉就回到表單，什麼都不存。 */
export function AccountConflict({ latest, mine, accounts, onLatest, onMine, onClose }: {
  latest: Account; mine: AccountValues; accounts: Account[]; onLatest: () => void; onMine: () => void; onClose: () => void;
}) {
  const { t, say, kindName } = useWords();
  const now = valuesOf(latest);
  const bank = (id: string) => accounts.find((account) => account.id === id)?.name ?? '';
  const day = (value: string) => (value ? t('ui.accounts.closing.monthly', { day: value }) : '');
  const row = (label: string, write: (values: AccountValues) => string) => [label, write(now), write(mine)] as const;
  const card = now.category === 'credit_card' || mine.category === 'credit_card';
  const rows = [
    row(t('ui.accounts.form.name'), ({ name }) => name.trim()),
    row(t('ui.accounts.form.kind'), ({ category }) => kindName(category)),
    row(t('features.common.currency'), ({ currency }) => currency),
    row(t(mine.category === 'credit_card' ? 'ui.accounts.form.initialDebt' : 'ui.accounts.form.initial'), ({ initial, currency }) => say(Number(initial.replaceAll(',', '')) || 0, currency)),
    ...(card ? [
      row(t('ui.accounts.form.closingDay'), ({ closingDay }) => day(closingDay)),
      row(t('ui.accounts.form.bank'), ({ linkedBankId }) => bank(linkedBankId)),
      row(t('ui.accounts.form.fee'), ({ fee }) => (fee ? `${fee}%` : '')),
    ] : []),
    row(t('ui.home.netWorth.title'), ({ excludeFromTotal }) => t(excludeFromTotal ? 'ui.accounts.excluded' : 'ui.accounts.included')),
  ];
  return (
    <Dialog open onOpenChange={(open) => { if (!open) onClose(); }}>
      <DialogContent className="acct-dialog">
        <DialogHeader>
          <DialogTitle>{t('ui.accounts.conflict.title')}</DialogTitle>
          <DialogDescription>{t('ui.accounts.conflict.hint')}</DialogDescription>
        </DialogHeader>
        <table className="acct-compare">
          <thead><tr><td /><th scope="col">{t('ui.accounts.conflict.latest')}</th><th scope="col">{t('ui.accounts.conflict.mine')}</th></tr></thead>
          <tbody>
            {rows.filter(([, a, b], at) => at === 0 || a !== b).map(([label, a, b]) => (
              <tr key={label}><th scope="row">{label}</th><td>{a || '—'}</td><td>{b || '—'}</td></tr>
            ))}
          </tbody>
        </table>
        <DialogFooter>
          <Button type="button" variant="outline" onClick={onMine}>{t('ui.accounts.conflict.useMine')}</Button>
          <Button type="button" onClick={onLatest}>{t('ui.accounts.conflict.useLatest')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
