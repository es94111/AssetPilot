'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { amountFromNumber, currencyDecimals, evaluateAmount } from '@/lib/amountExpression';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { ApiResponseError, getActiveLedgerId } from '@/lib/clientApi';
import { debtOf, round2, type Account, type Rates } from '../model';
import { isUncertain, readFrom, settle, write } from '../save';
import { useWords } from '../words';
import { createRefs, decimalsOf, methodFor, overpaid, payersFor, previewShares, repayTargets, sameDebts, targetId, type Method, type PayableCard, type Share } from './repayPlan';

/** 記好之後給人看的結果。payerLeft 是 null 代表已經記好，但還沒重讀到餘額。 */
export interface RepayResult { method: Method; payer: Account; date: string; amount: number; payerLeft: number | null; shares: Share[] }
interface Snapshot { cards: PayableCard[]; at: string }

const asCard = (card: Account): PayableCard => ({ id: card.id, name: card.name, currency: card.currency, debt: debtOf(card), debtInCardCurrency: debtOf(card) });

/** 問伺服器現在欠多少。信用卡還款用它算好的整數，轉帳直接看卡片的餘額。 */
async function readDebts(method: Method, payer: Account, cardId: string | null, ledgerId: string): Promise<Snapshot & { payerBalance: number | null }> {
  if (method === 'repayment') {
    const [reply, list] = await Promise.all([readFrom(`/api/accounts/${encodeURIComponent(payer.id)}/repayment-cards`, ledgerId), readFrom('/api/accounts', ledgerId)]);
    if (!Array.isArray(reply?.cards) || !Array.isArray(list)) throw new TypeError();
    return { cards: reply.cards, at: String(reply.snapshotAt ?? ''), payerBalance: list.find(({ id }: Account) => id === payer.id)?.balance ?? null };
  }
  const list = await readFrom('/api/accounts', ledgerId);
  if (!Array.isArray(list)) throw new TypeError();
  const card = list.find(({ id }: Account) => id === cardId);
  return { cards: card && debtOf(card) > 0 ? [asCard(card)] : [], at: '', payerBalance: list.find(({ id }: Account) => id === payer.id)?.balance ?? null };
}

/** 還款的內容、試算與送出。伺服器不會付款，只是記帳。 */
export function useRepayment({ accounts, rates, today, preferred }: { accounts: Account[]; rates: Rates['rates']; today: string; preferred?: string }) {
  const { t, reason } = useWords();
  const [ledgerId] = useState(getActiveLedgerId);
  // 還款途中清單會重讀。選項固定用打開時的，畫面才不會自己換。
  const [opened] = useState(accounts);
  const targets = useMemo(() => repayTargets(opened), [opened]);
  const [target, setTarget] = useState(() => targets.find((item) => targetId(item) === preferred) ?? targets[0]);
  const payers = useMemo(() => (target ? payersFor(target, opened) : []), [target, opened]);
  const [payerId, setPayerId] = useState(() => payers[0]?.id ?? '');
  const payer = payers.find(({ id }) => id === payerId) ?? payers[0];
  const method = target && payer ? methodFor(target, payer, opened) : null;
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [payerBalance, setPayerBalance] = useState<number | null>(null);
  const [loadError, setLoadError] = useState<unknown>(null);
  const [attempt, setAttempt] = useState(0);
  const [amountText, setAmountText] = useState('');
  const [date, setDate] = useState(today);
  const [agreed, setAgreed] = useState(false);
  const [error, setError] = useState<{ field: 'amount' | 'date' | 'agree' | 'form'; text: string } | null>(null);
  const [saving, setSaving] = useState(false);
  const [unsure, setUnsure] = useState(false);
  const [result, setResult] = useState<RepayResult | null>(null);
  const [refOf] = useState(createRefs);
  const busy = useRef(false);

  const cardId = target?.kind === 'card' ? target.card.id : null;
  const request = useRef(0);
  useEffect(() => {
    if (!payer || !method) return;
    const current = ++request.current;
    setSnapshot(null);
    setLoadError(null);
    readDebts(method, payer, cardId, ledgerId).then(
      (now) => { if (current === request.current) { setSnapshot(now); setPayerBalance(now.payerBalance); } },
      (failure) => { if (current === request.current) setLoadError(failure); },
    );
    return () => { request.current += 1; };
  }, [payer, method, cardId, ledgerId, attempt]);

  const evaluated = evaluateAmount(amountText, payer ? currencyDecimals(payer.currency) : 0);
  const amount = evaluated.status === 'ok' ? Number(evaluated.text) : NaN;
  const cards = snapshot?.cards ?? [];
  const debt = round2(cards.reduce((sum, card) => sum + card.debt, 0));
  const decimals = method && payer ? decimalsOf(method, payer.currency) : 0;
  /** 1 單位付款幣別是多少卡片幣別。匯率表沒有時，用伺服器算好的兩個欠款反推。 */
  const rate = useCallback((card: PayableCard) => {
    const toTwd = (currency: string) => (currency === 'TWD' ? 1 : rates.find((item) => item.currency === currency)?.rateToTwd);
    const from = toTwd(payer?.currency ?? 'TWD'), to = toTwd(card.currency);
    return from && to ? from / to : card.debtInCardCurrency / card.debt;
  }, [payer, rates]);
  const shares = payer && amount > 0 ? previewShares(cards, amount, payer.currency, rate) : null;
  const extra = amount > 0 ? overpaid(cards, amount) : 0;

  function problem(): { field: 'amount' | 'date' | 'agree'; text: string } | null {
    if (!(amount > 0) || !Number.isFinite(amount)) return { field: 'amount', text: t('ui.accounts.repay.amountMissing') };
    if (decimals === 0 && !Number.isInteger(amount)) return { field: 'amount', text: t('ui.accounts.repay.amountWhole') };
    if (round2(amount) !== amount) return { field: 'amount', text: t('ui.accounts.repay.amountCents') };
    if (cards.length > 1 && amount < cards.length) return { field: 'amount', text: t('ui.accounts.repay.amountSmall', { min: cards.length }) };
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return { field: 'date', text: t('ui.accounts.repay.dateMissing') };
    if (extra > 0 && !agreed) return { field: 'agree', text: t('ui.accounts.repay.agreeFirst') };
    return null;
  }

  const finish = (done: Share[], payerLeft: number | null = round2((payerBalance ?? payer!.balance) - amount)) => {
    setUnsure(false);
    setResult({ method: method!, payer: payer!, date, amount, payerLeft, shares: done });
    announceTransactionsChanged();
  };

  /** 伺服器算出來的才是帳上的數字。 */
  const fromServer = (allocations: { cardId: string; cardName: string; cardCurrency: string; amount: number; amountInCardCurrency: number; balanceAfter?: number }[]): Share[] => allocations.map((item) => {
    const before = cards.find(({ id }) => id === item.cardId)?.debtInCardCurrency ?? 0;
    return { id: item.cardId, name: item.cardName, currency: item.cardCurrency, debt: before, amount: item.amount, inCard: item.amountInCardCurrency, estimated: false, left: item.balanceAfter === undefined ? round2(before - item.amountInCardCurrency) : -item.balanceAfter };
  });

  /**
   * 以前就送過、伺服器認出是同一次時，手上的餘額可能已經扣過了，再減一次就錯了。
   * 重新讀帳上的餘額，讀不到就不寫，不用算的。
   */
  async function finishAgain(done: Share[]) {
    const list: Account[] | null = await readFrom('/api/accounts', ledgerId).then((reply) => (Array.isArray(reply) ? reply : null), () => null);
    const balanceOf = (id: string) => list?.find((item) => item.id === id)?.balance ?? null;
    const card = method === 'transfer' ? balanceOf(cardId!) : null;
    finish(method === 'transfer' ? done.map((share) => ({ ...share, left: card === null ? null : -card })) : done, balanceOf(payer!.id));
  }

  /** again：這次按下以前就送過同一份內容。確認中的重送不算，那時手上還是送出以前的餘額。 */
  async function send(balance = payerBalance, again = false) {
    const content = { method, payer: payer!.id, cardId, date, amount };
    const ref = refOf(content);
    ref.sent = true;
    const left = round2((balance ?? payer!.balance) - amount);
    if (method === 'transfer') {
      await write('POST', '/api/transactions/transfer', { fromId: payer!.id, toId: cardId, amount, date, note: t('ui.accounts.repay.note'), clientRef: ref.id }, ledgerId, (reply) => !!reply?.transferOut?.id);
      if (again) await finishAgain(shares!);
      else finish(shares!, left);
      return;
    }
    // 還不認得 clientRef 的伺服器會略過它，回應也沒有 inserted，照一般的新還款處理。
    const reply = await write<{ inserted?: boolean; allocations: Parameters<typeof fromServer>[0] }>('POST', '/api/accounts/credit-card-repayment', { fromAccountId: payer!.id, date, totalAmount: amount, clientRef: ref.id }, ledgerId, (data) => !!data?.summaryId && Array.isArray(data.allocations));
    if (reply.inserted === false) await finishAgain(fromServer(reply.allocations));
    else finish(fromServer(reply.allocations), left);
  }

  /**
   * 沒收到回應的信用卡還款：找看過欠款之後才記下、金額與帳戶都相同的那一筆。
   * clientRef 是第一道，這是第二道：伺服器不認得它時，也不會記成兩筆。
   */
  async function findRepayment(): Promise<Share[] | null> {
    const query = new URLSearchParams({ accountId: payer!.id, type: 'transfer', dateFrom: date, dateTo: date, page: '1', limit: '200' });
    const reply = await readFrom(`/api/transactions?${query}`, ledgerId);
    const rows = reply?.items ?? reply?.data;
    if (!Array.isArray(rows)) throw new TypeError();
    for (const id of new Set(rows.map((row: { repaymentSummaryId?: string }) => row.repaymentSummaryId).filter(Boolean))) {
      const summary = await readFrom(`/api/credit-card-repayment-summaries/${encodeURIComponent(String(id))}`, ledgerId);
      if (summary?.fromAccount?.id === payer!.id && Number(summary.totalAmount) === amount && Date.parse(summary.createdAt) >= Date.parse(snapshot!.at)) return fromServer(summary.allocations);
    }
    return null;
  }

  async function check() {
    try {
      if (method === 'transfer') { await send(); return; } // 同一個編號，已經記好的不會再記一筆
      const found = await findRepayment();
      if (found) { finish(found); return; }
      setUnsure(false);
      setError({ field: 'form', text: t('ui.accounts.save.notYet') });
      setAttempt((value) => value + 1);
    } catch (failure) {
      if (isUncertain(failure) || method === 'repayment') { setUnsure(true); return; }
      setUnsure(false);
      setError({ field: 'form', text: reason(failure) });
    }
  }

  async function run(work: () => Promise<void>) {
    if (busy.current) return;
    busy.current = true;
    setSaving(true);
    try { await work(); } finally {
      busy.current = false;
      setSaving(false);
    }
  }

  /** 先檢查再鎖住欄位，焦點才放得到有問題的那一欄。 */
  const save = () => {
    if (busy.current || !payer || !method || !snapshot) return;
    const wrong = problem();
    setError(wrong);
    if (!wrong) void run(() => submit(payer, method, snapshot));
  };

  async function submit(payer: Account, method: Method, snapshot: Snapshot) {
    const again = refOf({ method, payer: payer.id, cardId, date, amount }).sent;
    let balance: number | null;
    // 送出前再問一次。別的地方剛還過的話先停下來，不會多還。
    try {
      const now = await readDebts(method, payer, cardId, ledgerId);
      if (!sameDebts(now.cards, snapshot.cards)) {
        setSnapshot(now);
        setPayerBalance(now.payerBalance);
        setAgreed(false);
        setError({ field: 'form', text: t(now.cards.length ? 'ui.accounts.repay.changed' : 'ui.accounts.repay.cleared') });
        announceTransactionsChanged();
        return;
      }
      setSnapshot(now);
      setPayerBalance(balance = now.payerBalance);
    } catch (failure) {
      setError({ field: 'form', text: reason(failure) });
      return;
    }
    try {
      await send(balance, again);
    } catch (failure) {
      if (isUncertain(failure)) {
        setUnsure(true);
        await settle();
        announceTransactionsChanged();
        if (method === 'repayment') await check();
        return;
      }
      setError({ field: 'form', text: reason(failure) });
      // 伺服器算出來的欠款和剛才看到的不同，重讀一次，填好的金額留著。
      if (failure instanceof ApiResponseError && ['NoPayableCards', 'TotalAmountTooSmall'].includes(failure.code)) setAttempt((value) => value + 1);
    }
  }

  return {
    targets, target, payers, payer, method, cards, debt, payerBalance, shares, extra, decimals, amount, amountText, date, agreed, error, saving, unsure, result, loadError,
    loading: !snapshot && !loadError && !!method, locked: saving || unsure,
    pickTarget: (id: string) => {
      const next = targets.find((item) => targetId(item) === id);
      if (!next) return;
      setTarget(next);
      setPayerId(payersFor(next, opened)[0]?.id ?? '');
      setAmountText('');
      setAgreed(false);
      setError(null);
    },
    pickPayer: (id: string) => {
      const next = payers.find((item) => item.id === id);
      // 換成別的幣別時，原本的數字意思不同，清掉重填。
      if (next && next.currency !== payer?.currency) setAmountText('');
      setPayerId(id);
      setAgreed(false);
      setError(null);
    },
    setAmount: (text: string) => { setAmountText(text); setAgreed(false); setError(null); },
    fill: (value: number) => { setAmountText(amountFromNumber(value)); setAgreed(false); setError(null); },
    setDate: (value: string) => { setDate(value); setError(null); },
    setAgreed: (value: boolean) => { setAgreed(value); setError(null); },
    retryLoad: () => setAttempt((value) => value + 1),
    save,
    check: () => void run(check),
    isBusy: () => busy.current,
  };
}
