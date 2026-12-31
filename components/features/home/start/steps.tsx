'use client';

import { Plus } from 'lucide-react';
import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import type { Account } from '@/components/features/accounts/model';
import { AmountField, Failure } from '@/components/features/plan/parts';
import { useSubmit } from '@/components/features/plan/useSubmit';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { useToast } from '@/components/ui/Toast';
import { evaluateAmount, hasOperator, normalizeAmount } from '@/lib/amountExpression';
import { BudgetConflict, saveBudgets } from '@/lib/budgetSave';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi, Refused, UnclearReply, type LedgerApi } from '@/lib/saveOnce';
import type { HomeData } from '@/types/api';
import { useSay } from '../format';
import { useHomeData } from '../useHomeData';
import { budgetMonths, openingBalance, pocketOf } from './model';

/** 每一件都只填一個數字。存好以後首頁會自己更新。 */
function OneNumber({ label, hint, zero = false, save, onDone, children }: {
  label: string; hint: string; /** 可以填 0。 */ zero?: boolean; save: (amount: number) => Promise<unknown>; onDone: () => void; children?: ReactNode;
}) {
  const { t } = useT();
  const { busy, failure, run, clear } = useSubmit();
  const [text, setText] = useState('');
  const [problem, setProblem] = useState('');
  const submit = async () => {
    const { status, text: number } = evaluateAmount(text, 0);
    const isZero = zero && status === 'notPositive' && !hasOperator(normalizeAmount(text));
    if (status !== 'ok' && !isZero) { setProblem(t(status === 'empty' ? 'ui.start.missing' : `ui.add.${status}`)); return; }
    if (await run(() => save(isZero ? 0 : Number(number)))) onDone();
  };
  return (
    <form noValidate className="grid grid-cols-1 gap-3 pb-4" onSubmit={(event) => { event.preventDefault(); void submit(); }}>
      <p className="type-body text-pretty text-text2">{hint}</p>
      <div className="flex flex-wrap items-end gap-2">
        <AmountField className="min-w-0 flex-1 basis-44" label={label} value={text} error={problem || undefined} onChange={(value) => { setText(value); setProblem(''); clear(); }} />
        <Button type="submit" variant="secondary" loading={busy}>{failure ? t('ui.core.tryAgain') : t('ui.add.save')}</Button>
      </div>
      <Failure text={failure} />
      {children}
    </form>
  );
}

/** 字放得很大時換行，不能超出卡片被切掉。 */
const WRAPS = 'max-w-full whitespace-normal';

export function BudgetStep({ home, onDone }: { home: HomeData; onDone: () => void }) {
  const { t } = useT();
  const say = useSay();
  const toast = useToast();
  const months = budgetMonths(home.yearMonth, home.daysLeft);
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const save = async (amount: number) => {
    let taken = 0;
    try {
      // 這個月最後才存：它一存好這一件就算做完，前面的沒存到也看不出來了。
      for (const month of [...months].reverse()) {
        await saveBudgets(api, month, new Map([['', amount]]), new Map()).catch((error) => {
          if (!(error instanceof BudgetConflict)) throw error;
          // 別的裝置剛設好的月份維持原樣。
          if (month === home.yearMonth) taken = error.rows[0].amount;
        });
      }
    } finally {
      notifyDataChanged('budgets');
    }
    if (taken) toast(t('ui.start.budgetTaken', { amount: say(taken) }));
  };
  return <OneNumber label={t('ui.budget.totalAmount')} hint={t(months.length > 1 ? 'ui.start.budgetBoth' : 'ui.start.budgetHint')} save={save} onDone={onDone} />;
}

/** 每次都用帳上最新的餘額換算。讀完到送出之間帳戶被別處改過時，重讀一次再存。gone 是帳戶都不見了要說的話。 */
async function saveBalance(api: LedgerApi, id: string, now: number, gone: string) {
  for (let tries = 1; ; tries += 1) {
    const list = await api.get('/api/accounts') as Account[];
    if (!Array.isArray(list)) throw new UnclearReply();
    const account = list.find((item) => item.id === id) ?? pocketOf(list);
    if (!account) throw new Refused(gone);
    const initialBalance = openingBalance(account, now);
    try {
      await api.send('PUT', `/api/accounts/${encodeURIComponent(account.id)}`, { initialBalance, expectedUpdatedAt: account.updatedAt });
      // 剛好是 0 時，帳上和沒填過一樣，另外記下填過了。
      if (!initialBalance) await api.send('PUT', '/api/user/settings/start', { name: 'balance', putAway: true });
      return;
    } catch (error) {
      if (!(error instanceof ApiResponseError && error.status === 409) || tries >= 3) throw error;
    }
  }
}

export function BalanceStep({ onDone }: { onDone: () => void }) {
  const { t } = useT();
  const accounts = useHomeData<Account[]>('/api/accounts');
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const pocket = pocketOf(accounts.data ?? []);
  const more = <Link href="/finance/accounts" className={buttonVariants({ variant: 'ghost', size: 'sm', className: `-ms-3 justify-self-start ${WRAPS}` })}><Plus aria-hidden />{t('ui.start.balanceMore')}</Link>;
  // 現金帳戶被刪掉了，只能自己加一個。
  if (accounts.data && !pocket) return <div className="grid grid-cols-1 gap-1 pb-4"><p className="type-body text-text2">{t('ui.start.balanceHint')}</p>{more}</div>;
  const save = async (amount: number) => {
    try { await saveBalance(api, pocket?.id ?? '', amount, t('ui.start.noAccount')); } finally { notifyDataChanged('accounts'); }
  };
  return <OneNumber zero label={pocket?.name ?? t('ui.guide.cash')} hint={t('ui.start.balanceHint')} save={save} onDone={onDone}>{more}</OneNumber>;
}

export function RecurringStep() {
  const { t } = useT();
  return (
    <div className="grid grid-cols-1 gap-3 pb-4">
      <p className="type-body text-pretty text-text2">{t('ui.start.recurringHint')}</p>
      <Link href="/finance/recurring" className={buttonVariants({ variant: 'secondary', className: `justify-self-start ${WRAPS}` })}>{t('ui.recurring.add')}</Link>
    </div>
  );
}
