'use client';

import { CircleCheck } from 'lucide-react';
import Link from 'next/link';
import { useEffect, useRef } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button, buttonVariants } from '@/components/ui/button';
import { EmptyState } from '@/components/ui/EmptyState';
import { controlClass, Field, FieldFrame, SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Sheet } from '@/components/ui/Sheet';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { Ticket, TicketPart } from '@/components/ui/Ticket';
import { cn } from '@/lib/utils';
import { hasOperator } from '@/lib/amountExpression';
import { AmountInput } from '../../transactions/form/AmountInput';
import { debtOf, lastBillLeft, round2, shortDate, type Account, type Rates } from '../model';
import { useWords } from '../words';
import { targetId, type Share, type Target } from './repayPlan';
import { useRepayment, type RepayResult } from './useRepayment';

/** 記錄信用卡還款：先看欠多少，再填金額，送出前就看得到還完剩多少、扣完剩多少。 */
export function RepaySheet({ accounts, rates, today, preferred, onClose }: { accounts: Account[]; rates: Rates['rates']; today: string; preferred?: string; onClose: () => void }) {
  const { t, say } = useWords();
  const repay = useRepayment({ accounts, rates, today, preferred });
  const { target, payer, error, result, locked } = repay;
  const form = useRef<HTMLFormElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => { if (error && error.field !== 'form') form.current?.querySelector<HTMLElement>('[aria-invalid]')?.focus(); }, [error]);
  useEffect(() => { if (result) title.current?.focus(); }, [result]);
  const close = () => { if (!repay.isBusy()) onClose(); };

  const footer = result ? (
    <>
      <Link href={`/finance/transactions?accountId=${encodeURIComponent(result.payer.id)}&type=transfer`} className={buttonVariants({ variant: 'outline' })}>{t('ui.accounts.repay.see')}</Link>
      <Button type="button" onClick={onClose}>{t('features.accounts.repayment.resultDone')}</Button>
    </>
  ) : !target || !payer ? <Button type="button" variant="outline" onClick={onClose}>{t('common.close')}</Button>
    : repay.unsure && !repay.saving ? <Button type="button" onClick={repay.check}>{t('ui.accounts.save.check')}</Button> : (
      <>
        <Button type="button" variant="outline" disabled={repay.saving} onClick={close}>{t('common.cancel')}</Button>
        <Button type="submit" form="repay-form" loading={repay.saving} disabled={!repay.cards.length}>{t('ui.accounts.repay.save')}</Button>
      </>
    );
  return (
    <Sheet open onOpenChange={(open) => { if (!open) close(); }} title={t('features.accounts.repayment.title')} description={result ? undefined : t('ui.accounts.repay.onlyRecord')} footer={footer} className="acct-sheet">
      {result ? <Result result={result} today={today} heading={title} /> : !target ? (
        <EmptyState compact title={t('ui.accounts.repay.nothing')} hint={t('ui.accounts.repay.nothingHint')} />
      ) : (
        <form id="repay-form" ref={form} noValidate onSubmit={(event) => { event.preventDefault(); if (!repay.unsure) repay.save(); }}>
          <fieldset disabled={locked} className="acct-fields">
            <Targets targets={repay.targets} current={targetId(target)} onPick={repay.pickTarget} />
            {!payer ? <p className="acct-note is-warn">{t('ui.accounts.repay.noPayer', { currency: target.kind === 'card' ? target.card.currency : '' })}</p> : (
              <>
                <div className="acct-pair">
                  <SelectField
                    label={t('ui.accounts.repay.from')} value={payer.id} onChange={(event) => repay.pickPayer(event.target.value)}
                    options={repay.payers.map(({ id, name, currency }) => ({ value: id, label: currency === 'TWD' ? name : `${name}（${currency}）` }))}
                    hint={`${t('ui.accounts.balance')} ${say(repay.payerBalance ?? payer.balance, payer.currency)}`}
                  />
                  <Field label={t('features.accounts.repayment.paymentDate')} type="date" value={repay.date} error={error?.field === 'date' ? error.text : undefined} onChange={(event) => repay.setDate(event.target.value)} />
                </div>
                <div>
                  <FieldFrame label={t('ui.accounts.repay.amount')} error={error?.field === 'amount' ? error.text : undefined}>
                    {(control) => (
                      <span className="relative block">
                        <AmountInput {...control} inputMode="decimal" enterKeyHint="done" value={repay.amountText} onChange={repay.setAmount} className={cn(controlClass, 'acct-amount-input pe-16')} />
                        <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 end-3.5 flex items-center text-sm text-text2">{payer.currency}</span>
                      </span>
                    )}
                  </FieldFrame>
                  {hasOperator(repay.amountText) && repay.amount > 0 && <p className="type-body mt-1.5 text-text2">= <Money value={repay.amount} currency={payer.currency} className="font-semibold text-text" /></p>}
                  <QuickAmounts repay={repay} />
                </div>
                {repay.loading && <Loading><Skeleton className="h-28 w-full rounded-card" /></Loading>}
                {!!repay.loadError && <ErrorState className="px-0 py-4" title={t('ui.accounts.repay.debtFailed')} error={repay.loadError} onRetry={repay.retryLoad} />}
                {repay.shares && <Preview shares={repay.shares} payer={payer} amount={repay.amount} after={round2((repay.payerBalance ?? payer.balance) - repay.amount)} />}
                {repay.extra > 0 && (
                  <label className="acct-check acct-note is-warn">
                    <input type="checkbox" data-ui="" checked={repay.agreed} aria-invalid={error?.field === 'agree' || undefined} onChange={(event) => repay.setAgreed(event.target.checked)} />
                    <span><b>{t('ui.accounts.repay.over', { amount: say(repay.extra, payer.currency) })}</b><span className="type-sub block">{t('ui.accounts.repay.overHint')}</span>{error?.field === 'agree' && <span role="alert" className="type-sub mt-1 block font-semibold text-danger">{error.text}</span>}</span>
                  </label>
                )}
              </>
            )}
          </fieldset>
          {repay.unsure && <p role="alert" className="acct-note is-warn">{t(repay.saving ? 'ui.accounts.save.checking' : 'ui.accounts.repay.unsure')}</p>}
          {error?.field === 'form' && !repay.unsure && <p role="alert" className="acct-error">{error.text}</p>}
        </form>
      )}
    </Sheet>
  );
}

/** 還哪一張，或同一個帳戶扣款的一起還。 */
function Targets({ targets, current, onPick }: { targets: Target[]; current: string; onPick: (id: string) => void }) {
  const { t } = useWords();
  return (
    <fieldset>
      <legend className="mb-1.5 text-sm leading-5 font-semibold">{t('ui.accounts.repay.which')}</legend>
      <div className="acct-targets">
        {targets.map((target) => {
          const id = targetId(target);
          const card = target.kind === 'card' ? target.card : null;
          const same = target.kind === 'bank' && target.cards.every(({ currency }) => currency === target.bank.currency);
          return (
            <label key={id}>
              <input type="radio" data-ui="" name="repay-target" value={id} checked={id === current} onChange={() => onPick(id)} />
              <span className="min-w-0 flex-1">
                <b>{card ? card.name : t('ui.accounts.repay.together', { count: target.kind === 'bank' ? target.cards.length : 0 })}</b>
                {target.kind === 'bank' && <span className="type-sub block text-text2">{t('ui.accounts.repay.togetherHint', { bank: target.bank.name })}</span>}
              </span>
              <span className="text-end">
                <span className="type-sub block text-text2">{t('ui.accounts.owed')}</span>
                {card ? <Money value={debtOf(card)} currency={card.currency} className="font-semibold" />
                  : target.kind === 'bank' && <Money value={round2(target.cards.reduce((sum, item) => sum + (same ? debtOf(item) : Math.abs(item.twdAccumulated)), 0))} currency={same ? target.bank.currency : 'TWD'} className="font-semibold" />}
              </span>
            </label>
          );
        })}
      </div>
    </fieldset>
  );
}

/** 一按就填好：全部欠款，或上一期帳單還差的。 */
function QuickAmounts({ repay }: { repay: ReturnType<typeof useRepayment> }) {
  const { t, say } = useWords();
  const { target, payer, cards, debt, decimals } = repay;
  if (!cards.length || !payer || !target) return null;
  const bill = target.kind === 'card' && target.card.currency === payer.currency ? lastBillLeft(target.card) : null;
  const usable = bill !== null && bill > 0 && bill < debt && (decimals > 0 || Number.isInteger(bill));
  const full = decimals === 0 ? Math.ceil(debt) : debt;
  return (
    <div className="mt-2 flex flex-wrap gap-2">
      <Button type="button" variant="outline" size="sm" className="whitespace-normal" onClick={() => repay.fill(full)}>{t('ui.accounts.repay.all', { amount: say(full, payer.currency) })}</Button>
      {usable && <Button type="button" variant="outline" size="sm" className="whitespace-normal" onClick={() => repay.fill(bill)}>{t('ui.accounts.repay.bill', { amount: say(bill, payer.currency) })}</Button>}
    </div>
  );
}

const Left = ({ share, words }: { share: Share; words: ReturnType<typeof useWords> }) => share.left !== null && (
  <span className={share.left < 0 ? 'text-warn' : undefined}>
    {words.t(share.left < 0 ? 'ui.accounts.repay.extra' : 'ui.accounts.repay.left')} {share.estimated && `${words.t('ui.accounts.roughly')} `}<Money value={Math.abs(share.left)} currency={share.currency} className="font-semibold" />
  </span>
);

/** 票券：每張卡還多少、還完剩多少，下面是從哪個帳戶扣、扣完剩多少。 */
function Preview({ shares, payer, amount, after }: { shares: Share[]; payer: Account; amount: number; after: number | null }) {
  const words = useWords();
  const { t } = words;
  return (
    <div role="group" aria-label={t('ui.accounts.repay.preview')} data-repay-preview="">
      <Ticket className="acct-ticket">
        <TicketPart>
          <ul className="acct-shares">
            {shares.map((share) => (
              <li key={share.id}>
                <span className="min-w-0 flex-1"><b>{share.name}</b><span className="type-sub block text-text2"><Left share={share} words={words} /></span></span>
                <span className="text-end">
                  <Money value={share.amount} currency={payer.currency} className="type-amount-row" />
                  {share.currency !== payer.currency && <span className="type-sub block text-text2">{share.estimated && `${t('ui.accounts.roughly')} `}<Money value={share.inCard} currency={share.currency} /></span>}
                </span>
              </li>
            ))}
          </ul>
        </TicketPart>
        <TicketPart>
          <ul className="acct-shares">
            <li>
              <span className="min-w-0 flex-1"><b>{payer.name}</b><span className={`type-sub block ${(after ?? 0) < 0 ? 'text-warn' : 'text-text2'}`}>{t('ui.accounts.repay.payerLeft')} <Money value={after} currency={payer.currency} className="font-semibold" />{(after ?? 0) < 0 && `，${t('ui.accounts.repay.short')}`}</span></span>
              <Money value={-amount} currency={payer.currency} className="type-amount-row" />
            </li>
          </ul>
        </TicketPart>
      </Ticket>
    </div>
  );
}

function Result({ result, today, heading }: { result: RepayResult; today: string; heading: React.RefObject<HTMLHeadingElement | null> }) {
  const { t, say } = useWords();
  return (
    <div data-repay-result="">
      <h3 ref={heading} tabIndex={-1} className="type-section flex items-center gap-2 outline-none"><CircleCheck aria-hidden="true" className="size-6 text-income" />{t('ui.accounts.repay.done')}</h3>
      <p className="type-body mt-1 mb-4 text-text2">{t('ui.accounts.repay.doneHint', { date: shortDate(result.date, today), bank: result.payer.name, amount: say(result.amount, result.payer.currency) })}</p>
      <Preview shares={result.shares} payer={result.payer} amount={result.amount} after={result.payerLeft} />
    </div>
  );
}
