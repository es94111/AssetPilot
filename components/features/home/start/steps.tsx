'use client';

import { Plus } from 'lucide-react';
import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import type { Account } from '@/components/features/accounts/model';
import { AmountField, Failure } from '@/components/features/plan/parts';
import { useSubmit } from '@/components/features/plan/useSubmit';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { evaluateAmount } from '@/lib/amountExpression';
import { BudgetConflict, saveBudgets } from '@/lib/budgetSave';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi, UnclearReply, type LedgerApi } from '@/lib/saveOnce';
import type { HomeData } from '@/types/api';
import { useHomeData } from '../useHomeData';
import { budgetMonths, openingBalance, pocketOf } from './model';

/** 每一件都只填一個數字。存好以後首頁會自己更新。 */
function OneNumber({ label, hint, zero = false, save, onDone, children }: {
  label: string; hint: string; /** 可以填 0。 */ zero?: boolean; save: (amount: number) => Promise<unknown>; onDone: () => void; children?: ReactNode;
}) {
  const { t } = useT();
  const { busy, failure, run, clear } = useSubmit();
  const [text, setText] = useState('');
  const [missing, setMissing] = useState(false);
  const submit = async () => {
    const result = evaluateAmount(text, 0), amount = result.status === 'ok' ? Number(result.text) : NaN;
    if (!(amount > 0 || (zero && amount === 0))) { setMissing(true); return; }
    if (await run(() => save(amount))) onDone();
  };
  return (
    <form noValidate className="grid gap-3 pb-4" onSubmit={(event) => { event.preventDefault(); void submit(); }}>
      <p className="type-body text-pretty text-text2">{hint}</p>
      <div className="flex flex-wrap items-end gap-2">
        <AmountField className="min-w-0 flex-1 basis-44" label={label} value={text} error={missing ? t('ui.start.missing') : undefined} onChange={(value) => { setText(value); setMissing(false); clear(); }} />
        <Button type="submit" variant="secondary" loading={busy}>{failure ? t('ui.core.tryAgain') : t('ui.add.save')}</Button>
      </div>
      <Failure text={failure} />
      {children}
    </form>
  );
}

export function BudgetStep({ home, onDone }: { home: HomeData; onDone: () => void }) {
  const { t } = useT();
  const months = budgetMonths(home.yearMonth, home.daysLeft);
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const save = async (amount: number) => {
    try {
      // 別的裝置剛設好的月份維持原樣，其他的照樣存。
      for (const month of months) await saveBudgets(api, month, new Map([['', amount]]), new Map()).catch((error) => { if (!(error instanceof BudgetConflict)) throw error; });
    } finally {
      notifyDataChanged('budgets');
    }
  };
  return <OneNumber label={t('ui.budget.totalAmount')} hint={t(months.length > 1 ? 'ui.start.budgetBoth' : 'ui.start.budgetHint')} save={save} onDone={onDone} />;
}

/** 每次都用帳上最新的餘額換算。讀完到送出之間又記了一筆時，重讀一次再存。 */
async function saveBalance(api: LedgerApi, id: string, now: number) {
  for (let tries = 1; ; tries += 1) {
    const list = await api.get('/api/accounts') as Account[];
    if (!Array.isArray(list)) throw new UnclearReply();
    const account = list.find((item) => item.id === id) ?? pocketOf(list);
    if (!account) return;
    try {
      await api.send('PUT', `/api/accounts/${encodeURIComponent(account.id)}`, { initialBalance: openingBalance(account, now), expectedUpdatedAt: account.updatedAt });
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
  const more = <Link href="/finance/accounts" className={buttonVariants({ variant: 'ghost', size: 'sm', className: '-ms-3 justify-self-start' })}><Plus aria-hidden />{t('ui.start.balanceMore')}</Link>;
  // 現金帳戶被刪掉了，只能自己加一個。
  if (accounts.data && !pocket) return <div className="grid gap-1 pb-4"><p className="type-body text-text2">{t('ui.start.balanceHint')}</p>{more}</div>;
  const save = async (amount: number) => {
    try { await saveBalance(api, pocket?.id ?? '', amount); } finally { notifyDataChanged('accounts'); }
  };
  return <OneNumber zero label={pocket?.name ?? t('ui.guide.cash')} hint={t('ui.start.balanceHint')} save={save} onDone={onDone}>{more}</OneNumber>;
}

export function RecurringStep() {
  const { t } = useT();
  return (
    <div className="grid gap-3 pb-4">
      <p className="type-body text-pretty text-text2">{t('ui.start.recurringHint')}</p>
      <Link href="/finance/recurring" className={buttonVariants({ variant: 'secondary', className: 'justify-self-start' })}>{t('ui.recurring.add')}</Link>
    </div>
  );
}
