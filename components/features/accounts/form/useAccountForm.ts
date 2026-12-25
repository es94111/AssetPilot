'use client';

import { useRef, useState } from 'react';
import { useToast } from '@/components/ui/Toast';
import { apiGet, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { newQueueId } from '@/lib/offlineQueueCore';
import type { Account } from '../model';
import { isConflict, isGone, isUncertain, readFrom, settle, write } from '../save';
import { useWords } from '../words';
import { bodyOf, emptyValues, isSaved, problemOf, valuesOf, type AccountField, type AccountValues } from './accountForm';

/** 新增或編輯一個帳戶。每次打開表單用一個新的。 */
export function useAccountForm({ account, accounts, onClose, onSaved }: { account?: Account; accounts: Account[]; onClose: () => void; onSaved: (id: string) => void }) {
  const { t, reason } = useWords();
  const show = useToast();
  // 帳本在打開時就固定，之後換了帳本也不會存錯地方。
  const [ledgerId] = useState(getActiveLedgerId);
  const [known] = useState(() => new Set(accounts.map(({ id }) => id)));
  /** 新增的識別碼。沒收到回應再送一次時，伺服器認得出是同一個帳戶。 */
  const [clientRef] = useState(newQueueId);
  /** 編輯時對照的內容和版本。選了「用我改的」之後換成最新的。 */
  const [base, setBase] = useState(account);
  const [values, setValues] = useState<AccountValues>(() => (account ? valuesOf(account) : emptyValues('TWD')));
  const [error, setError] = useState<{ field: AccountField | 'form'; text: string } | null>(null);
  const [saving, setSaving] = useState(false);
  /** 送出後沒收到回應，還不知道有沒有存好。這時候不能再送一次。 */
  const [unsure, setUnsure] = useState(false);
  const [conflict, setConflict] = useState<Account | null>(null);
  const touched = useRef(false);
  const busy = useRef(false);

  const set = (patch: Partial<AccountValues>) => {
    touched.current = true;
    setError(null);
    setValues((old) => ({ ...old, ...patch }));
  };
  /** 新帳戶的幣別預設用設定的主要幣別。讀回來以前已經開始填，就不換。 */
  const loadDefaultCurrency = async () => {
    const { defaultCurrency } = await apiGet('/api/user/settings/default-currency').catch(() => ({ defaultCurrency: '' }));
    const code = String(defaultCurrency || '').toUpperCase();
    if (/^[A-Z]{3}$/.test(code) && !touched.current) setValues((old) => ({ ...old, currency: code }));
  };

  const finish = (id: string) => {
    notifyDataChanged('accounts');
    show(t(base ? 'ui.accounts.form.saved' : 'ui.accounts.form.added', { name: values.name.trim() }), 'success');
    onClose();
    onSaved(id);
  };

  /** 問伺服器剛才那次有沒有存好。還是問不到就留在「不確定」，讓使用者等一下再按。 */
  async function check() {
    let list: Account[];
    try {
      list = await readFrom('/api/accounts', ledgerId);
      if (!Array.isArray(list)) throw new TypeError();
    } catch {
      setUnsure(true);
      return;
    }
    setUnsure(false);
    if (!base) {
      const added = list.find((item) => !known.has(item.id) && isSaved(item, values));
      if (added) finish(added.id);
      else setError({ field: 'form', text: t('ui.accounts.save.notYet') });
      return;
    }
    const now = list.find(({ id }) => id === base.id);
    if (!now) setError({ field: 'form', text: t('ui.accounts.form.gone') });
    else if (now.updatedAt === base.updatedAt) setError({ field: 'form', text: t('ui.accounts.save.notYet') });
    else if (isSaved(now, values)) finish(now.id);
    else setConflict(now);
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
  const save = (against = base) => {
    if (busy.current) return;
    const problem = problemOf(values, against && valuesOf(against));
    setError(problem && { field: problem.field, text: t(problem.text) });
    if (!problem) void run(() => submit(against));
  };

  async function submit(against?: Account) {
    const before = against && valuesOf(against);
    const body = bodyOf(values, before);
    if (against && !Object.keys(body).length) {
      onClose();
      return;
    }
    try {
      if (against) {
        await write('PUT', `/api/accounts/${encodeURIComponent(against.id)}`, { ...body, expectedUpdatedAt: against.updatedAt }, ledgerId, (reply) => reply?.ok === true);
        finish(against.id);
      } else {
        const added = await write<Account & { inserted?: boolean }>('POST', '/api/accounts', { ...body, clientRef }, ledgerId, (reply) => typeof reply?.id === 'string' && !!reply.id);
        // 上一次其實有存到，之後又改了內容：把那一個換成現在的內容。
        if (added.inserted === false && !isSaved(added, values)) await submit(added);
        else finish(added.id);
      }
    } catch (failure) {
      if (isUncertain(failure)) {
        setUnsure(true);
        await settle();
        notifyDataChanged('accounts');
        await check();
      } else if (isConflict(failure) || isGone(failure)) {
        notifyDataChanged('accounts');
        await check();
      } else {
        setError({ field: 'form', text: reason(failure) });
      }
    }
  }

  return {
    base, values, set, error, saving, unsure, conflict, loadDefaultCurrency,
    locked: saving || unsure,
    save: () => save(),
    check: () => void run(check),
    /** 看過帳上現在的內容，仍然存自己改的。 */
    useMine: () => {
      const latest = conflict!;
      setConflict(null);
      setBase(latest);
      save(latest);
    },
    /** 改用帳上現在的內容，自己改的不要了。 */
    useLatest: () => {
      setBase(conflict!);
      setValues(valuesOf(conflict!));
      setConflict(null);
    },
    dismissConflict: () => { setConflict(null); setError({ field: 'form', text: t('ui.accounts.conflict.title') }); },
    close: () => { if (!busy.current) onClose(); },
  };
}

export type AccountFormModel = ReturnType<typeof useAccountForm>;
