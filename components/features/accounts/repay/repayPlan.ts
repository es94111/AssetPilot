import { allocateRepayment } from '@/lib/creditCardRepaymentAllocation';
import { currencyDecimals } from '@/lib/amountExpression';
import { newQueueId } from '@/lib/offlineQueueCore';
import { debtOf, isCard, round2, type Account } from '../model';

/** 伺服器算好的欠款，GET /api/accounts/{付款帳戶}/repayment-cards 的一列。 */
export interface PayableCard {
  id: string;
  name: string;
  currency: string;
  /** 換成付款帳戶幣別的整數，至少 1。 */
  debt: number;
  debtInCardCurrency: number;
}

/**
 * 還哪些卡：一張，或同一個帳戶扣款的每一張。
 * 伺服器的「信用卡還款」一定把金額分給這個帳戶扣款的每一張卡，不能只挑其中幾張。
 */
export type Target = { kind: 'card'; card: Account } | { kind: 'bank'; bank: Account; cards: Account[] };
export const targetId = (target: Target) => (target.kind === 'card' ? target.card.id : `bank:${target.bank.id}`);

export const isPayable = (account: Account) => isCard(account) && debtOf(account) > 0;

export function repayTargets(accounts: readonly Account[]): Target[] {
  const cards = accounts.filter(isPayable);
  const together = accounts.flatMap((bank): Target[] => {
    const own = bank.category === 'bank' ? cards.filter((card) => card.linkedBankId === bank.id) : [];
    return own.length > 1 ? [{ kind: 'bank', bank, cards: own }] : [];
  });
  return [...together, ...cards.map((card): Target => ({ kind: 'card', card }))];
}

/**
 * repayment：伺服器的信用卡還款，在鎖住之後才重算欠款。金額是付款帳戶幣別的整數。
 * transfer：同幣別的轉帳，重送不會變成兩筆。
 */
export type Method = 'repayment' | 'transfer';

/** 這個帳戶能不能還這張卡、用哪一種。null 是不能：幣別不同，而且不是只扣這一張卡的帳戶。 */
export function methodFor(target: Target, payer: Account, accounts: readonly Account[]): Method | null {
  if (isCard(payer)) return null;
  if (target.kind === 'bank') return payer.id === target.bank.id ? 'repayment' : null;
  const { card } = target;
  const own = payer.category === 'bank' && card.linkedBankId === payer.id;
  const alone = own && accounts.filter((other) => isPayable(other) && other.linkedBankId === payer.id).length === 1;
  if (payer.currency === card.currency) {
    // 外幣有小數。信用卡還款只收整數，會還不完，所以改用轉帳。
    return alone && currencyDecimals(payer.currency) === 0 ? 'repayment' : 'transfer';
  }
  return alone ? 'repayment' : null;
}

/** 可以拿來還的帳戶。平常扣款的排第一，再來是其他銀行，最後是現金之類的。 */
export function payersFor(target: Target, accounts: readonly Account[]): Account[] {
  const usual = target.kind === 'card' ? target.card.linkedBankId : target.bank.id;
  const rank = (account: Account) => (account.id === usual ? 0 : account.category === 'bank' ? 1 : 2);
  return accounts.filter((account) => methodFor(target, account, accounts) !== null).sort((a, b) => rank(a) - rank(b));
}

export const decimalsOf = (method: Method, currency: string) => (method === 'repayment' ? 0 : currencyDecimals(currency));

export interface Share {
  id: string;
  name: string;
  currency: string;
  /** 還款前的欠款，卡片幣別。 */
  debt: number;
  /** 付款帳戶幣別。 */
  amount: number;
  /** 卡片幣別。和付款帳戶不同幣別時是估計，實際以伺服器為準。 */
  inCard: number;
  estimated: boolean;
  /** 還完還欠多少，卡片幣別。負數是多繳，null 是已經記好、但還沒重讀到餘額。 */
  left: number | null;
}

/** 每一張卡分到多少、還完剩多少。金額還不能用時是 null。rate 是 1 單位付款幣別等於多少卡片幣別。 */
export function previewShares(cards: readonly PayableCard[], amount: number, payerCurrency: string, rate: (card: PayableCard) => number): Share[] | null {
  if (!cards.length || !(amount > 0)) return null;
  let amounts = [amount];
  if (cards.length > 1) {
    if (!Number.isSafeInteger(amount) || amount < cards.length) return null;
    amounts = allocateRepayment(amount, cards.map(({ id, debt }) => ({ id, debt }))).map((share) => share.amount);
  }
  return cards.map((card, at) => {
    const estimated = card.currency !== payerCurrency;
    const inCard = estimated ? round2(amounts[at] * rate(card)) : amounts[at];
    return { id: card.id, name: card.name, currency: card.currency, debt: card.debtInCardCurrency, amount: amounts[at], inCard, estimated, left: round2(card.debtInCardCurrency - inCard) };
  });
}

/**
 * 防重複的識別碼。同一份內容一直是同一個，重按不會變成兩筆；改過內容是另一次還款，要換新的，
 * 否則伺服器會回傳舊的那一次。改回原本的內容時，識別碼也要一樣。
 */
export function createRefs() {
  const refs = new Map<string, { id: string; sent: boolean }>();
  return (content: unknown) => {
    const key = JSON.stringify(content);
    let ref = refs.get(key);
    if (!ref) refs.set(key, ref = { id: newQueueId(), sent: false });
    return ref;
  };
}

/** 比欠款多付多少，付款帳戶幣別。 */
export const overpaid = (cards: readonly PayableCard[], amount: number) => Math.max(0, round2(amount - cards.reduce((sum, card) => sum + card.debt, 0)));

/** 送出前重新問過的欠款，和畫面上看到的一樣嗎？ */
export const sameDebts = (a: readonly PayableCard[], b: readonly PayableCard[]) =>
  a.length === b.length && a.every((card) => b.some((other) => other.id === card.id && other.debt === card.debt && other.debtInCardCurrency === card.debtInCardCurrency));
