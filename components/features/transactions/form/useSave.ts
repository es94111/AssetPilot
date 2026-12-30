import { useCallback, useEffect, useRef, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { ApiResponseError, apiDelete, getActiveLedgerId, isNetworkError, isUncertain } from '@/lib/clientApi';
import { cancelQueuedItem, enqueueOffline } from '@/lib/clientOfflineQueue';
import { useHideAmounts } from '@/lib/displayPreferences';
import { formatMoney } from '@/lib/money';
import { createTransactionSender, isBadReply } from './createTransaction';
import { createEditSender } from './editTransaction';
import { buildRequest } from './formValues';
import { uploadPhotos } from '../list/photos';
import { describeRecord, todayTotal, undoRecord } from './savedRecord';
import type { SavedRecord } from './types';
import type { TransactionFormModel } from './useTransactionForm';

export interface Tally {
  count: number;
  message: string;
  undo?: () => void;
}

/** 送出、離線、復原，以及沒存就關閉。所有「不能記成兩筆」的規則在 createTransaction.ts。 */
export function useSave(form: TransactionFormModel, { original, onClose, onSaved, onNext }: {
  /** 編輯中的那一筆，打開表單時的內容。 */
  original?: any;
  onClose: () => void;
  onSaved: () => void;
  /** 連續記帳，下一筆可以開始打了。 */
  onNext: () => void;
}) {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
  const showToast = useToast();
  const [hidden] = useHideAmounts();
  const [saving, setSaving] = useState(false);
  /** 剛存好：按鈕上的轉圈換成勾。視窗關掉前，或連續記帳的下一筆開始前看得到。 */
  const [done, setDone] = useState(false);
  useEffect(() => {
    if (!done || finished.current) return;
    const timer = setTimeout(() => setDone(false), 900);
    return () => clearTimeout(timer);
  }, [done]);
  /** 連續記帳：手機由右上角開關，電腦按 Ctrl+Enter。 */
  const [continuous, setContinuous] = useState(false);
  const [tally, setTally] = useState<Tally | null>(null);
  /** 別的地方改過同一筆時，帳上現在的內容。 */
  const [conflict, setConflict] = useState<Record<string, any> | null>(null);
  const busy = useRef(false);
  /** 已經存好、正在關閉。關閉動畫期間再按存好，不能用同一個識別碼把剛記好的改掉。 */
  const finished = useRef(false);
  const edits = useRef<ReturnType<typeof createEditSender> | null>(null);
  if (original) edits.current ??= createEditSender(original);
  const sender = useRef<ReturnType<typeof createTransactionSender> | null>(null);
  sender.current ??= createTransactionSender({
    reload: () => void announceTransactionsChanged(),
    unsureMessage: () => t('ui.add.unsure'),
  });

  const undo = useCallback(async (record: SavedRecord, item: string) => {
    const outcome = await undoRecord(record);
    announceTransactionsChanged(); // 沒收到回應時，也可能已經刪掉了
    if (outcome === 'done') showToast(t('ui.add.undone', { item }), 'success');
    else showToast(t(outcome === 'gone' ? 'ui.add.undoGone' : 'ui.add.undoFailed'), outcome === 'gone' ? 'info' : 'error');
    return outcome;
  }, [showToast, t]);

  const undoQueued = useCallback((ref: string, item: string) => {
    const done = cancelQueuedItem(ref);
    showToast(t(done ? 'ui.add.undone' : 'ui.add.undoFailed', { item }), done ? 'success' : 'error');
    return done;
  }, [showToast, t]);

  /** 記好之後的提示。連續記帳時寫在表單裡，通知會擋住鍵盤。 */
  const announce = (next: boolean, message: string, runUndo?: () => Promise<boolean> | boolean) => {
    if (!next) {
      showToast(message, 'success', runUndo && { action: { label: t('ui.app.undo'), onClick: () => void runUndo() } });
      return;
    }
    setTally((now) => {
      const count = (now?.count ?? 0) + 1;
      return {
        count, message,
        undo: runUndo && (() => {
          setTally((current) => current && { ...current, undo: undefined });
          void Promise.resolve(runUndo()).then((done) => {
            if (done) setTally((current) => (current && current.count > 1 ? { count: current.count - 1, message: '' } : null));
          });
        }),
      };
    });
  };

  const record = (reply: any): SavedRecord => {
    const { values, transfer, category, currency, edit } = form;
    const saved = transfer ? reply?.transferOut : reply;
    // 沿用上次那一筆，或之後又傳了照片時，回應裡的時間已經不是最新的。
    const fresh = !edit && reply?.inserted !== false && form.receipt.files.length === 0;
    return {
      id: String(saved?.id ?? ''),
      ledgerId: getActiveLedgerId(),
      updatedAt: fresh ? Number(saved?.updatedAt) || undefined : undefined,
      type: values.type,
      title: category?.name || values.note.trim() || t(transfer ? 'features.transactions.transfer' : `features.transactions.typeLabels.${values.type}`),
      amount: String(form.amount),
      currency,
      date: values.date,
      counted: values.type === 'expense' && !values.excludeFromStats,
    };
  };

  const finish = (next: boolean) => {
    form.lock(false);
    form.forgetDraft();
    setDone(true);
    if (next) {
      sender.current!.renew();
      form.startNext();
      onNext();
    } else {
      finished.current = true;
      onClose();
      onSaved();
    }
  };

  async function saveEdit(id: string) {
    const { body } = buildRequest(form.values, form.amount, form.exchange.feeApplies);
    const { files, removed } = form.receipt;
    let latest: Record<string, any> | null;
    try {
      latest = await edits.current!.send(body, { auto: form.exchange.autoFee, stored: form.exchange.storedFee });
    } catch (error) {
      // 不確定有沒有改到、或已經被刪掉時，後面的清單也要換成帳上現在的樣子。
      const gone = error instanceof ApiResponseError && error.status === 404;
      if (gone || isUncertain(error)) announceTransactionsChanged();
      if (gone) throw new Error(t('ui.add.editGone'));
      throw isNetworkError(error) ? new Error(t('ui.add.offline')) : error;
    }
    if (latest) {
      announceTransactionsChanged();
      setConflict(latest);
      return;
    }
    let kept = 0;
    for (const photo of removed) {
      await apiDelete(`/api/transactions/${id}/attachments/${photo}`).catch((error) => {
        if (!(error instanceof ApiResponseError && error.status === 404)) kept += 1;
      });
    }
    let warning = kept ? t('ui.add.photosKept', { count: kept }) : '';
    try {
      if (files.length > 0) await uploadPhotos(id, files, t('features.transactions.messages.photoUploadFailed'));
    } catch (error) {
      warning = error instanceof Error ? error.message : '';
    }
    const item = describeRecord({ ...record({ id }) }, { today: form.today, hidden });
    finish(false);
    announceTransactionsChanged();
    if (warning) showToast(t('features.transactions.updatedWithWarning', { message: warning }), 'error');
    else showToast(t('ui.add.edited', { item }), 'success');
  }

  async function saveNew(next: boolean) {
    const { transfer, today } = form;
    const files = transfer ? [] : form.receipt.files;
    const request = buildRequest(form.values, form.amount, form.exchange.feeApplies);
    const send = sender.current!;
    // 瀏覽器說沒有連線、之前也沒送出過，才確定伺服器沒有收到，可以直接收回。
    const neverSent = navigator.onLine === false && !send.unsure;
    let reply: any;
    try {
      reply = await send.create(request, form.keepDraft);
    } catch (error) {
      if (!isNetworkError(error)) throw error;
      const { ref } = send;
      const { persisted } = enqueueOffline(transfer ? 'transfer' : 'transaction', request.body, ref);
      // 存不進這個瀏覽器時不能說已經存好。
      if (!persisted) throw new Error(t('features.offline.saveFailed'));
      const item = describeRecord(record(null), { today, hidden });
      finish(next);
      const message = files.length ? t('features.offline.queuedPhotosSkipped', { count: files.length }) : t('features.offline.queued');
      announce(next, message, neverSent ? () => undoQueued(ref, item) : undefined);
      return;
    }
    const saved = record(reply);
    let warning = '';
    try {
      if (files.length > 0) await uploadPhotos(saved.id, files, t('features.transactions.messages.photoUploadFailed'));
    } catch (error) {
      warning = error instanceof Error ? error.message : '';
    }
    const item = describeRecord(saved, { today, hidden });
    finish(next);
    announceTransactionsChanged();
    if (warning) showToast(t('features.transactions.createdWithWarning', { message: warning }), 'error');
    const runUndo = saved.id ? async () => (await undo(saved, item)) === 'done' : undefined;
    if (next) {
      announce(true, t('ui.add.saved', { item }), runUndo);
      return;
    }
    // 合計要再問一次伺服器，不必等它就能做別的事。
    void todayTotal(saved, today).then((total) => {
      const sum = total === null || hidden ? '' : `・${t('ui.add.todayTotal', { amount: formatMoney(total) })}`;
      announce(false, t('ui.add.saved', { item }) + sum, runUndo);
    });
  }

  async function save(next = continuous) {
    if (!canWrite || busy.current || finished.current) return;
    if (form.status === 'loading') {
      form.fail('form', t('ui.add.stillLoading'));
      return;
    }
    // 不知道有哪些帳戶與分類時不能存，否則會悄悄記成沒有帳戶、沒有分類。
    if (form.status === 'failed') {
      form.retry();
      form.fail('form', t('ui.add.loadFailed'));
      return;
    }
    if (form.exchange.feeUnknown) {
      if (form.exchange.feeFailed) form.exchange.retryFee();
      form.fail('form', t(form.exchange.feeFailed ? 'ui.add.feeUnknown' : 'ui.add.stillLoading'));
      return;
    }
    const problem = form.check();
    if (problem) {
      form.fail(problem.field, problem.message);
      return;
    }
    // 送出的內容就是畫面上的內容，之後才回來的辨識結果不能再改。
    form.receipt.discardScan();
    form.clearError();
    busy.current = true;
    form.lock(true);
    setSaving(true);
    setDone(false);
    try {
      if (form.edit) await saveEdit(form.editId);
      else await saveNew(next);
    } catch (error) {
      form.fail('form', isBadReply(error) ? t('ui.add.oddReply') : error instanceof Error ? error.message : String(error));
      if (!form.edit) form.keepDraft(sender.current!.snapshot());
    }
    busy.current = false;
    form.lock(false);
    setSaving(false);
  }

  const keep = () => { if (!finished.current) form.keepDraft(sender.current!.snapshot()); };
  const latest = useRef(keep);
  useEffect(() => { latest.current = keep; });
  useEffect(() => {
    // 分頁被關掉或系統收走時也留著。送出中的已經留過，不能蓋掉。
    const onHide = () => { if (!busy.current) latest.current(); };
    window.addEventListener('pagehide', onHide);
    return () => window.removeEventListener('pagehide', onHide);
  }, []);

  return {
    canWrite, saving, done, tally, continuous, setContinuous, conflict,
    /** 關掉比較的視窗，回到表單繼續改。 */
    dismissConflict: () => { setConflict(null); form.fail('form', t('ui.add.conflictTitle')); },
    /** 看過帳上現在的內容，仍然存自己改的。 */
    overwrite: () => {
      edits.current!.accept(conflict!);
      setConflict(null);
      void save(false);
    },
    save: (next?: boolean): void => { void save(next); },
    /** 已經存好、正在關閉。 */
    isFinished: () => finished.current,
    /** 可以關閉時留下內容並關閉。送出中不能關。 */
    close: () => {
      if (busy.current) return;
      if (!form.edit) keep();
      onClose();
    },
    resume: () => {
      const attempt = form.resumeDraft();
      if (attempt) sender.current!.restore(attempt);
    },
  };
}

export type SaveModel = ReturnType<typeof useSave>;
