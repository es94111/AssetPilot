'use client';

import { useEffect, useRef, useState, useSyncExternalStore, type KeyboardEvent, type RefObject } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Presence } from '@/components/ui/Presence';
import { useBackToClose } from '@/components/ui/useBackToClose';
import type { AmountHandle } from './AmountInput';
import { EditConflict } from './EditConflict';
import { EditDelete } from './EditDelete';
import { PhoneLayout } from './PhoneLayout';
import type { TransactionFormInitial } from './types';
import { useSave } from './useSave';
import { useTransactionForm } from './useTransactionForm';
import { quickChoices, WideLayout } from './WideLayout';

export type { TransactionFormInitial } from './types';

export interface TransactionFormProps {
  open: boolean;
  mode: 'create' | 'edit';
  initial?: TransactionFormInitial;
  onClose: () => void;
  /** 存好之後呼叫，這時表單已經關閉。頁面靠 useTransactionsChanged 或 DATA_CHANGED_EVENT 更新。 */
  onSaved?: () => void;
  /** 在編輯畫面刪掉那一筆之後呼叫，這時表單已經關閉。 */
  onDeleted?: () => void;
}

// 和外框相同：高度不到 480px 的是橫放的手機，用手機的版面。
const WIDE = '((min-width: 37.5em) and (min-height: 480px)) or (min-width: 75em)';
const onWidthChange = (listener: () => void) => {
  const query = window.matchMedia(WIDE);
  query.addEventListener('change', listener);
  return () => query.removeEventListener('change', listener);
};

/** 記一筆與編輯交易。手機是全螢幕加數字鍵盤，平板與電腦是 560 寬的對話框。 */
export default function TransactionForm({ open, mode, initial, onClose, onSaved, onDeleted }: TransactionFormProps) {
  const { canWrite } = useActiveLedger();
  const wide = useSyncExternalStore(onWidthChange, () => window.matchMedia(WIDE).matches, () => true);
  const close = useRef(onClose);
  const amount = useRef<AmountHandle>(null);
  const origin = useRef<HTMLElement | null>(null);
  const shown = open && canWrite;
  const wasShown = useRef(false);
  // 每次打開都是全新的表單與識別碼。關閉動畫還沒跑完就再打開時，舊的還在畫面上，要靠 key 換掉。
  const round = useRef(0);
  if (shown && !wasShown.current && typeof document !== 'undefined') {
    round.current += 1;
    origin.current = document.activeElement as HTMLElement | null;
  }
  wasShown.current = shown;
  /** 別的地方改過，使用者選了帳上現在的內容，用它重新開始改。 */
  const [latest, setLatest] = useState<{ round: number; row: any } | null>(null);
  const row = latest?.round === round.current ? latest.row : undefined;
  const [asking, setAsking] = useState(false);
  // 問要不要放棄時，瀏覽紀錄已經退回一格；選「繼續編輯」後再放一格，下次返回才不會直接離開。
  // 按了返回卻沒有關掉表單時（正在儲存、只收起刪除的視窗），也要把那一格放回去。
  const [returned, setReturned] = useState(false);
  useEffect(() => { if (returned) setReturned(false); }, [returned]);
  useBackToClose(shown && !wide && !asking && !returned, () => { close.current(); setReturned(true); });

  // 等表單收回自己那一格瀏覽紀錄，頁面才能關掉下面的面板。兩個同時收會漏掉一格。
  const afterDelete = () => {
    onClose();
    if (!onDeleted) return;
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      window.removeEventListener('popstate', finish);
      onDeleted();
    };
    window.addEventListener('popstate', finish);
    setTimeout(finish, 500);
  };

  return (
    <Dialog open={shown} onOpenChange={(next) => { if (!next) close.current(); }}>
      <DialogContent
        showCloseButton={wide}
        className={wide ? 'max-w-[calc(100%-2rem)] p-6 sm:max-w-[35rem]' : 'txf-screen ui-rise top-0 left-0 block max-h-none max-w-none translate-x-0 translate-y-0 rounded-none border-0 p-0 sm:max-w-none dark:border-0'}
        initialFocus={() => { amount.current?.focus(); return false; }}
        finalFocus={() => {
          const from = origin.current;
          if (from?.isConnected && from !== document.body && from.getClientRects().length) return from;
          // 用快速鍵打開時沒有按過任何東西，焦點放回內容的最前面。交給對話框的話，它會自己挑第一顆按鈕，例如「上個月」。
          document.getElementById('main-content')?.focus({ preventScroll: true });
          return false;
        }}
      >
        <FormBody
          key={`${round.current}-${row?.updatedAt ?? ''}`} mode={mode} initial={row ? { transaction: row } : initial}
          onLatest={(next) => setLatest({ round: round.current, row: { ...initial?.transaction, ...next, attachmentCount: next.attachments?.length ?? 0 } })}
          wide={wide} amountBox={amount} asking={asking} setAsking={setAsking} closeRef={close} onClose={onClose} onSaved={onSaved} onDeleted={afterDelete}
        />
      </DialogContent>
    </Dialog>
  );
}

/** 只在打開時掛載，每次都是新的內容與新的識別碼。 */
function FormBody({ mode, initial, wide, amountBox, asking, setAsking, closeRef, onClose, onSaved, onDeleted, onLatest }: Omit<TransactionFormProps, 'open' | 'onDeleted'> & {
  onDeleted: () => void; onLatest: (row: Record<string, any>) => void;
  wide: boolean; amountBox: RefObject<AmountHandle | null>; asking: boolean; setAsking: (asking: boolean) => void; closeRef: RefObject<() => void>;
}) {
  const { t } = useT();
  const form = useTransactionForm({ mode, initial });
  /** 儲存時欄位都鎖住，游標會不見。存完放回原來的位置，連續記帳則回到金額。 */
  const cursor = useRef<HTMLElement | 'amount' | null>(null);
  const model = useSave(form, { original: form.edit ? initial?.transaction : undefined, onClose, onSaved: () => onSaved?.(), onNext: () => { cursor.current = 'amount'; } });
  const { saving, conflict, isFinished } = model;
  useEffect(() => {
    if (saving || isFinished()) return;
    const back = cursor.current;
    cursor.current = null;
    if (back === 'amount') amountBox.current?.focus();
    else if (!conflict && back?.isConnected) back.focus({ preventScroll: true });
  // eslint-disable-next-line react-hooks/exhaustive-deps -- isFinished 只讀 ref
  }, [saving, conflict, amountBox]);
  // 沿用正在關閉的視窗時，視窗不會自己把游標移到金額。
  useEffect(() => { amountBox.current?.focus(); }, [amountBox]);
  const [before] = useState(form.values);
  const [deleting, setDeleting] = useState(false);

  const save = {
    ...model,
    save: (next?: boolean) => { cursor.current = document.activeElement as HTMLElement | null; model.save(next); },
  };

  // 編輯時改過的內容沒有地方留，關掉前先問。
  const edited = form.edit && (form.receipt.files.length > 0 || form.receipt.removed.size > 0 || form.exchange.feeTouched
    || (['type', 'amount', 'currency', 'categoryId', 'accountId', 'date', 'note', 'excludeFromStats', 'fxRate'] as const).some((key) => form.values[key] !== before[key])
    || form.values.tagIds.join() !== before.tagIds.join());
  const requestClose = () => {
    if (saving) return;
    if (conflict) { save.dismissConflict(); return; }
    if (deleting) { setDeleting(false); return; }
    if (edited) setAsking(true);
    else save.close();
  };
  useEffect(() => { closeRef.current = requestClose; });

  // 有錯誤時把游標帶到那一格。
  const { error } = form;
  useEffect(() => {
    if (!error) return;
    if (error.field === 'amount') amountBox.current?.focus();
    else document.getElementById({ category: 'transaction-category', date: 'transaction-date', from: 'transaction-from', to: 'transaction-to', currency: 'transaction-currency-code', form: '' }[error.field])?.focus();
  }, [error, amountBox]);

  const onKeyDown = (event: KeyboardEvent<HTMLFormElement>) => {
    const composing = event.nativeEvent.isComposing || event.keyCode === 229;
    if (event.key === 'Enter') {
      // 注音、倉頡選字的 Enter 不能送出。
      if (composing) event.preventDefault();
      else if (event.ctrlKey || event.metaKey) {
        event.preventDefault();
        save.save(!form.edit);
      }
      return;
    }
    if (composing || form.edit || form.transfer || event.ctrlKey || event.metaKey || event.shiftKey) return;
    // 在分類上按 1～3；在其他欄位按 Alt+1～3，才不會把店名或金額裡的數字吃掉。
    const digit = /^(?:Digit|Numpad)([1-3])$/.exec(event.code)?.[1];
    const onCategory = (event.target as HTMLElement).id === 'transaction-category';
    const choice = digit && (event.altKey || onCategory) ? quickChoices(form)[Number(digit) - 1] : undefined;
    if (!choice) return;
    event.preventDefault();
    form.pickCategory(choice.id);
  };

  const title = t(form.edit ? 'features.transactions.edit' : 'mobileLegacy.addTransaction');
  return (
    <>
      <DialogTitle className="sr-only">{title}</DialogTitle>
      <form noValidate aria-busy={saving || undefined} className="contents" onSubmit={(event) => { event.preventDefault(); save.save(); }} onKeyDown={onKeyDown}>
        <fieldset disabled={saving} className="contents">
          {wide
            ? <WideLayout form={form} save={{ ...save, close: requestClose }} amountBox={amountBox} title={title} />
            : <PhoneLayout form={form} save={{ ...save, close: requestClose }} amountBox={amountBox} onDelete={() => setDeleting(true)} />}
        </fieldset>
      </form>
      <p role="status" className="sr-only">{saving && t('common.saving')}</p>
      <Presence>{conflict && <EditConflict form={form} latest={conflict} onLatest={() => onLatest(conflict)} onMine={save.overwrite} onClose={save.dismissConflict} />}</Presence>
      <Presence>{deleting && <EditDelete form={form} tx={initial?.transaction} onClose={() => setDeleting(false)} onDeleted={() => { setDeleting(false); onDeleted(); }} />}</Presence>
      <Dialog open={asking} onOpenChange={setAsking}>
        <DialogContent showCloseButton={false}>
          <DialogHeader><DialogTitle>{t('ui.add.discardTitle')}</DialogTitle></DialogHeader>
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => setAsking(false)}>{t('ui.add.keepEditing')}</Button>
            <Button type="button" variant="danger" onClick={() => { setAsking(false); save.close(); }}>{t('ui.add.discard')}</Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
