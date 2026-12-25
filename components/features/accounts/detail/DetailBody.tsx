'use client';

import { ChevronRight, ClipboardCheck } from 'lucide-react';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { Button } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { closingOf, debtOf, hasNoRate, isCard, lastBillLeft, shortDate, type Account, type Rates } from '../model';
import { useWords } from '../words';
import { BalanceTrend } from './BalanceTrend';
import { Cycles } from './Cycles';
import { RecentTransactions } from './RecentTransactions';
import { Section } from './Section';

/** 一個帳戶的全部：餘額、信用卡這一期、走勢、最近交易、每期帳單和設定。 */
export function DetailBody({ account, accounts, rates, today, canWrite, onEdit, onRepay, onOpen, onRate }: {
  account: Account; accounts: Account[]; rates: Rates['rates']; today: string; canWrite: boolean;
  onEdit: () => void; onRepay: (cardId: string) => void; onOpen: (id: string) => void; onRate: (currency: string) => void;
}) {
  const { t, kindName } = useWords();
  const card = isCard(account);
  const foreign = account.currency !== 'TWD';
  const noRate = hasNoRate(account, rates);
  const bank = accounts.find(({ id }) => id === account.linkedBankId);
  const cards = accounts.filter((other) => isCard(other) && other.linkedBankId === account.id);
  const owed = debtOf(account);
  const twd = Math.abs(account.twdAccumulated);
  const rate = Number(account.balance) !== 0 ? account.twdAccumulated / account.balance : rates.find(({ currency }) => currency === account.currency)?.rateToTwd;
  const state = card ? (owed > 0 ? 'ui.accounts.owed' : account.balance > 0 ? 'ui.accounts.prepaid' : 'ui.accounts.owed') : 'ui.accounts.balance';
  const tags = [card && !account.isActive && t('features.accounts.cardDisabled'), account.excludeFromTotal && t('ui.accounts.excluded')].filter(Boolean);
  return (
    <div className="acct-detail">
      <div>
        <h3 className="acct-detail-name">{account.name}</h3>
        <p className="type-sub text-text2">{[kindName(account.category), ...tags].join(' · ')}</p>
        <p className="type-sub mt-3 text-text2">{t(state)}</p>
        <Money value={card ? Math.abs(account.balance) : account.balance} currency={account.currency} symbol fit className="acct-detail-amount" />
        {foreign && !noRate && (
          <p className="type-body text-text2">
            {t('ui.accounts.about')} <Money value={card ? twd : account.twdAccumulated} />
            {rate ? <span className="type-sub">（{t('ui.accounts.rates.one', { currency: account.currency, rate: rateText(rate) })}）</span> : null}
          </p>
        )}
        {noRate && (
          <div className="acct-note is-warn">
            <p>{t('ui.accounts.noRateLong', { currency: account.currency })}</p>
            {canWrite && <Button type="button" variant="outline" onClick={() => onRate(account.currency)}>{t('ui.accounts.rates.fill', { currency: account.currency })}</Button>}
          </div>
        )}
      </div>

      {card && <CardFacts account={account} today={today} canWrite={canWrite} onEdit={onEdit} />}
      {card && canWrite && owed > 0 && <Button type="button" variant="secondary" className="w-full" onClick={() => onRepay(account.id)}>{t('ui.accounts.repay.one')}</Button>}

      {cards.length > 0 && (
        <Section title={t('ui.accounts.detail.cards')}>
          <ul className="acct-lines">
            {cards.map((item) => (
              <li key={item.id}>
                <button type="button" onClick={() => onOpen(item.id)}>
                  <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">{item.name}</span>
                  <span className="text-end"><span className="type-sub text-text2">{t(item.balance > 0 ? 'ui.accounts.prepaid' : 'ui.accounts.owed')} </span><Money value={Math.abs(item.balance)} currency={item.currency} className="font-semibold" /></span>
                  <ChevronRight aria-hidden="true" className="size-4 shrink-0 text-text3" />
                </button>
              </li>
            ))}
          </ul>
        </Section>
      )}

      <Section title={t(card ? 'ui.accounts.trend.titleCard' : 'ui.accounts.trend.title')}><BalanceTrend account={account} /></Section>
      <RecentTransactions account={account} accounts={accounts} today={today} />
      {card && account.statementClosingDay !== null && <Cycles account={account} today={today} />}

      <Section title={t('ui.accounts.detail.settings')}>
        <dl className="acct-facts">
          <Fact name={t('features.common.currency')} value={account.currency} />
          {card && <Fact name={t('ui.accounts.form.bank')} value={bank?.name ?? t('ui.accounts.detail.notSet')} />}
          {card && <Fact name={t('ui.accounts.form.closingDay')} value={account.statementClosingDay === null ? t('ui.accounts.detail.notSet') : t('ui.accounts.closing.monthly', { day: account.statementClosingDay })} />}
          {card && account.overseasFeeRate !== null && <Fact name={t('ui.accounts.form.fee')} value={`${Number(account.overseasFeeRate)}%`} />}
          <Fact name={t(card ? 'ui.accounts.form.initialDebt' : 'ui.accounts.form.initial')} value={<Money value={card ? -(account.initialBalance ?? 0) : account.initialBalance ?? 0} currency={account.currency} />} />
          <Fact name={t('ui.home.netWorth.title')} value={t(account.excludeFromTotal ? 'ui.accounts.excluded' : 'ui.accounts.included')} />
        </dl>
        <Link href={`/finance/reconciliation?accountId=${encodeURIComponent(account.id)}`} className="acct-link-row">
          <ClipboardCheck aria-hidden="true" strokeWidth={1.75} className="size-5 shrink-0 text-text2" />
          <span className="min-w-0 flex-1"><b>{t('ui.accounts.detail.reconcile')}</b><span className="type-sub block text-text2">{t(canWrite ? 'ui.accounts.detail.reconcileHint' : 'ui.accounts.detail.reconcileViewer')}</span></span>
          <ChevronRight aria-hidden="true" className="size-4 shrink-0 text-text3" />
        </Link>
      </Section>
    </div>
  );
}

/** 匯率最多寫四位有意義的小數：31.42、0.2085。 */
export const rateText = (rate: number) => String(Number(rate.toFixed(rate < 1 ? 5 : 4)));

const Fact = ({ name, value }: { name: string; value: ReactNode }) => <div><dt>{name}</dt><dd>{value}</dd></div>;

/** 這一期與上一期。伺服器沒有繳款截止日與最低應繳，寫清楚「以帳單為準」，不自己推算。 */
function CardFacts({ account, today, canWrite, onEdit }: { account: Account; today: string; canWrite: boolean; onEdit: () => void }) {
  const { t } = useWords();
  const closing = closingOf(account, today);
  if (!closing) {
    if (!canWrite) return null;
    return (
      <div className="acct-note">
        <p>{t('ui.accounts.closing.why')}</p>
        <Button type="button" variant="outline" onClick={onEdit}>{t('ui.accounts.closing.set')}</Button>
      </div>
    );
  }
  const left = lastBillLeft(account);
  return (
    <div className="acct-cycle">
      <div>
        <p className="acct-cycle-date">{shortDate(closing.date)}</p>
        <p className="type-sub text-text2">{t(closing.days === 0 ? 'ui.accounts.closing.todayShort' : 'ui.accounts.closing.daysShort', { count: closing.days })}</p>
      </div>
      <dl>
        <div><dt>{t('ui.accounts.closing.spent')}</dt><dd><Money value={account.cycleSpending} currency={account.currency} /></dd></div>
        {left !== null && (
          <div>
            <dt>{t('ui.accounts.closing.lastBill')}<span className="type-sub block text-text2">{account.lastCycleStart && account.lastCycleEnd && `${shortDate(account.lastCycleStart)}–${shortDate(account.lastCycleEnd)}`}</span></dt>
            <dd><Money value={account.lastCycleSpending} currency={account.currency} /><span className="type-sub block font-normal text-text2">{t('ui.accounts.closing.paid')} <Money value={account.lastCyclePayment ?? 0} currency={account.currency} /></span></dd>
          </div>
        )}
      </dl>
      <p className="type-sub text-text2">{t('ui.accounts.closing.noDue')}</p>
    </div>
  );
}
