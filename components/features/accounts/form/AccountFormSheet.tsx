'use client';

import { useEffect, useRef, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { currencyName } from '@/lib/currencyName';
import { KIND_IDS, type Account, type Rates } from '../model';
import { transactionsOf } from '../save';
import { useWords } from '../words';
import { AccountConflict } from './AccountConflict';
import { useAccountForm } from './useAccountForm';

const COMMON = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'KRW'];
const OTHER = 'other';

/** 新增與編輯。必填的只有名稱，其他都有預設或標「選填」；信用卡才有的欄位只在選信用卡時出現。 */
export function AccountForm({ account, accounts, rates, onClose, onSaved }: { account?: Account; accounts: Account[]; rates: Rates['rates']; onClose: () => void; onSaved: (id: string) => void }) {
  const { t, kindName } = useWords();
  const form = useAccountForm({ account, accounts, onClose, onSaved });
  const { values, set, error, locked, base } = form;
  const box = useRef<HTMLFormElement>(null);
  const [custom, setCustom] = useState(false);
  const [used, setUsed] = useState(0);
  const card = values.category === 'credit_card';

  useEffect(() => {
    if (!account) { void form.loadDefaultCurrency(); return; }
    let active = true;
    // 已經有交易的帳戶不能換幣別，先鎖起來，不要填完才被拒絕。
    transactionsOf(account.id).then((count) => { if (active) setUsed(count); }, () => {});
    return () => { active = false; };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps -- 只在打開時讀一次

  // 有錯時把焦點放到那一欄。
  useEffect(() => { if (error && error.field !== 'form') box.current?.querySelector<HTMLElement>('[aria-invalid]')?.focus(); }, [error]);

  const wrong = (field: string) => (error?.field === field ? error.text : undefined);
  const codes = [...new Set([...COMMON, ...rates.map(({ currency }) => currency), ...(custom ? [] : [values.currency])])].filter(Boolean);
  const banks = accounts.filter(({ category, id }) => category === 'bank' && id !== account?.id);
  // 舊資料裡不認得的類型留著，不會因為改名就被換掉。
  const kinds = KIND_IDS.includes(values.category) ? KIND_IDS : [values.category, ...KIND_IDS];
  return (
    <Sheet
      open onOpenChange={(open) => { if (!open) form.close(); }} title={t(account ? 'ui.accounts.form.edit' : 'ui.accounts.form.add')} className="acct-sheet"
      footer={form.unsure && !form.saving ? <Button type="button" onClick={form.check}>{t('ui.accounts.save.check')}</Button> : (
        <>
          <Button type="button" variant="outline" disabled={form.saving} onClick={form.close}>{t('common.cancel')}</Button>
          <Button type="submit" form="account-form" loading={form.saving}>{t(account ? 'ui.accounts.form.saveEdit' : 'ui.accounts.form.save')}</Button>
        </>
      )}
    >
      <form id="account-form" ref={box} noValidate onSubmit={(event) => { event.preventDefault(); if (!form.unsure) form.save(); }}>
        <fieldset disabled={locked} className="acct-fields">
          <Field label={t('ui.accounts.form.name')} value={values.name} maxLength={80} autoComplete="off" required placeholder={t(card ? 'ui.accounts.form.nameCard' : 'ui.accounts.form.nameHint')} error={wrong('name')} onChange={(event) => set({ name: event.target.value })} />
          <SelectField label={t('ui.accounts.form.kind')} value={values.category} options={kinds.map((kind) => ({ value: kind, label: kindName(kind) }))} onChange={(event) => set({ category: event.target.value })} />
          <SelectField
            label={t('features.common.currency')} value={custom ? OTHER : values.currency} disabled={used > 0} hint={used > 0 ? t('ui.accounts.form.currencyLocked', { count: used }) : undefined}
            onChange={(event) => { const next = event.target.value; setCustom(next === OTHER); set({ currency: next === OTHER ? '' : next }); }}
          >
            {codes.map((code) => <option key={code} value={code}>{currencyName(code)}</option>)}
            <option value={OTHER}>{t('ui.add.otherCurrency')}</option>
          </SelectField>
          {custom && (
            <Field
              label={t('ui.add.currencyCode')} value={values.currency} maxLength={3} autoFocus autoCapitalize="characters" autoComplete="off" placeholder="THB" error={wrong('currency')}
              onChange={(event) => set({ currency: event.target.value.toUpperCase().replace(/[^A-Z]/g, '') })}
            />
          )}
          <Field
            label={t(card ? 'ui.accounts.form.initialDebt' : 'ui.accounts.form.initial')} optional inputMode="decimal" autoComplete="off" value={values.initial} placeholder="0" suffix={values.currency || undefined} error={wrong('initial')}
            hint={t(card ? 'ui.accounts.form.initialDebtHint' : 'ui.accounts.form.initialHint')}
            onChange={(event) => set({ initial: event.target.value })}
          />
          {card && (
            <>
              <SelectField
                label={t('ui.accounts.form.closingDay')} optional value={values.closingDay} hint={t('ui.accounts.form.closingDayHint')} onChange={(event) => set({ closingDay: event.target.value })}
                options={[{ value: '', label: t('ui.accounts.detail.notSet') }, ...Array.from({ length: 31 }, (_, at) => ({ value: String(at + 1), label: t(at < 28 ? 'ui.accounts.form.day' : 'ui.accounts.form.dayLate', { day: at + 1 }) }))]}
              />
              <SelectField
                label={t('ui.accounts.form.bank')} optional value={values.linkedBankId} hint={t('ui.accounts.form.bankHint')} onChange={(event) => set({ linkedBankId: event.target.value })}
                options={[{ value: '', label: t('ui.accounts.detail.notSet') }, ...banks.map(({ id, name }) => ({ value: id, label: name }))]}
              />
              <Field label={t('ui.accounts.form.fee')} optional inputMode="decimal" autoComplete="off" value={values.fee} placeholder="1.5" suffix="%" hint={t('ui.accounts.form.feeHint')} error={wrong('fee')} onChange={(event) => set({ fee: event.target.value })} />
            </>
          )}
          <label className="acct-check">
            <input type="checkbox" data-ui="" checked={values.excludeFromTotal} onChange={(event) => set({ excludeFromTotal: event.target.checked })} />
            <span><b>{t('ui.accounts.excluded')}</b><span className="type-sub block text-text2">{t('ui.accounts.form.excludeHint')}</span></span>
          </label>
        </fieldset>
        {form.unsure && <p role="alert" className="acct-note is-warn">{t(form.saving ? 'ui.accounts.save.checking' : 'ui.accounts.save.unsure')}</p>}
        {error?.field === 'form' && !form.unsure && <p role="alert" className="acct-error">{error.text}</p>}
      </form>
      <Presence>{form.conflict && base && <AccountConflict latest={form.conflict} mine={values} accounts={accounts} onLatest={form.useLatest} onMine={form.useMine} onClose={form.dismissConflict} />}</Presence>
    </Sheet>
  );
}
