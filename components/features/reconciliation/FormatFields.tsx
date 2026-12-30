'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import type { useApiData } from '@/hooks/useApiData';
import { ApiResponseError } from '@/lib/clientApi';
import { RECONCILIATION_DATE_FORMATS, RECONCILIATION_PROFILE_TEMPLATES } from '@/lib/reconciliationUi';
import { isUncertain, NotSent, write } from '../accounts/save';
import { Note } from '../data-transfer/Note';
import { checkSettings, DELIMITERS, fromProfile, MAX_SKIP, toProfile, type Columns, type Settings } from './statement';
import type { SavedProfile } from './types';

const FIELDS: (keyof Columns)[] = ['date', 'description', 'amount', 'debit', 'credit', 'fitid'];

/** 檔案的格式：欄位對應、分隔符號、日期寫法。平常自動認得，認錯時才要動。 */
export function FormatFields({ settings, headers, issue, locked, profiles, profileId, ledgerId, onChange, onApply, onSaved }: {
  settings: Settings; headers: readonly string[]; issue: ReturnType<typeof checkSettings>; locked: boolean;
  profiles: ReturnType<typeof useApiData<{ profiles: SavedProfile[] }>>; profileId: string; ledgerId: string;
  onChange: (next: Settings) => void; onApply: (id: string) => void; onSaved: (id: string) => void;
}) {
  const { t } = useT();
  const show = useToast();
  const [name, setName] = useState('');
  const [busy, setBusy] = useState('');
  const [error, setError] = useState('');
  const [asking, setAsking] = useState(false);
  const set = (patch: Partial<Settings>) => onChange({ ...settings, ...patch });
  const saved = profiles.data?.profiles ?? [];
  const using = saved.find(({ id }) => id === profileId);
  const label = (header: string) => (/^#\d+$/.test(header) ? t('ui.reconcile.format.nth', { number: header.slice(1) }) : header);

  function setColumn(field: keyof Columns, value: string) {
    const columns = { ...settings.columns, [field]: value };
    // 金額只能用一種寫法，選了一邊就清掉另一邊，不必自己先清。
    if (value && field === 'amount') { columns.debit = ''; columns.credit = ''; }
    if (value && (field === 'debit' || field === 'credit')) columns.amount = '';
    set({ columns });
  }

  const why = (failure: unknown) => {
    if (failure instanceof NotSent) return t('ui.reconcile.import.offline');
    if (isUncertain(failure)) { profiles.reload(); return t('ui.reconcile.format.unsure'); }
    return failure instanceof ApiResponseError ? failure.message : t('ui.reconcile.format.saveFailed');
  };
  async function save() {
    const wanted = name.trim();
    if (!wanted) { setError(t('ui.reconcile.format.needName')); return; }
    setBusy('save');
    setError('');
    try {
      const { profile } = await write<{ profile: SavedProfile }>('POST', '/api/reconciliation/profiles', { name: wanted, profile: toProfile(settings) }, ledgerId, (reply) => !!reply?.profile?.id);
      show(t('ui.reconcile.format.savedAs', { name: wanted }), 'success');
      setName('');
      profiles.reload();
      onSaved(profile.id);
    } catch (failure) { setError(why(failure)); } finally { setBusy(''); }
  }
  async function remove() {
    if (!using) return;
    setBusy('delete');
    setError('');
    try {
      await write('DELETE', `/api/reconciliation/profiles?id=${encodeURIComponent(using.id)}`, undefined, ledgerId, (reply) => !!reply);
      show(t('ui.reconcile.format.deleted', { name: using.name }), 'success');
      onSaved('');
      profiles.reload();
    } catch (failure) { setError(why(failure)); } finally { setBusy(''); setAsking(false); }
  }

  return (
    <fieldset disabled={locked || !!busy} className="grid min-w-0 grid-cols-1 gap-5 py-1">
      {issue && <Note tone="warn" role="status">{issue.issue === 'missingColumn' ? t('ui.reconcile.format.missingColumn', { name: label(issue.column ?? '') }) : t(`ui.reconcile.format.${issue.issue}`)}</Note>}
      {profiles.error ? <Note tone="warn" action={<Button type="button" variant="outline" onClick={profiles.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.reconcile.format.loadFailed')}</Note> : null}
      <div className="rec-fields">
        {saved.length > 0 && (
          <SelectField label={t('ui.reconcile.format.saved')} value={profileId} onChange={(event) => onApply(event.target.value)}>
            <option value="" disabled>{t('ui.reconcile.format.noneSaved')}</option>
            {saved.map((profile) => <option key={profile.id} value={profile.id}>{profile.name}</option>)}
          </SelectField>
        )}
        <SelectField label={t('ui.reconcile.format.template')} value="" onChange={(event) => { const found = RECONCILIATION_PROFILE_TEMPLATES[Number(event.target.value)]; if (found) onChange({ ...fromProfile(found.profile), delimiter: settings.delimiter, skipRows: settings.skipRows, hasHeader: settings.hasHeader }); }}>
          <option value="" disabled>{t('ui.reconcile.format.pickTemplate')}</option>
          {RECONCILIATION_PROFILE_TEMPLATES.map((template, index) => <option key={template.labelKey} value={index}>{t(template.labelKey)}</option>)}
        </SelectField>
      </div>
      <div className="rec-fields">
        {FIELDS.map((field) => {
          const value = settings.columns[field];
          return (
            <SelectField key={field} label={t(`ui.reconcile.format.column.${field}`)} value={value} onChange={(event) => setColumn(field, event.target.value)}>
              <option value="">{t(field === 'date' ? 'ui.reconcile.format.pickColumn' : 'ui.reconcile.format.noColumn')}</option>
              {[...new Set(headers.filter(Boolean))].map((header) => <option key={header} value={header}>{label(header)}</option>)}
              {value && !headers.includes(value) && <option value={value}>{label(value)}</option>}
            </SelectField>
          );
        })}
      </div>
      <p className="type-sub -mt-3 text-text2">{t('ui.reconcile.format.amountHint')}</p>
      <div className="rec-fields">
        <SelectField label={t('ui.reconcile.format.sign')} value={settings.amountSign} onChange={(event) => set({ amountSign: event.target.value as Settings['amountSign'] })} options={[{ value: 'signed', label: t('ui.reconcile.format.signBank') }, { value: 'credit_card', label: t('ui.reconcile.format.signCard') }]} />
        <SelectField label={t('ui.reconcile.format.date')} value={settings.dateFormat} onChange={(event) => set({ dateFormat: event.target.value as Settings['dateFormat'] })} options={RECONCILIATION_DATE_FORMATS.map((value) => ({ value, label: value === 'auto' ? t('ui.reconcile.format.dateAuto') : value }))} />
        <SelectField label={t('ui.reconcile.format.delimiter')} value={settings.delimiter} onChange={(event) => set({ delimiter: event.target.value })} options={DELIMITERS.map((value, index) => ({ value, label: t(`ui.reconcile.format.delimiters.${['comma', 'semicolon', 'tab'][index]}`) }))} />
        <Field label={t('ui.reconcile.format.skip')} type="number" inputMode="numeric" min={0} max={MAX_SKIP} value={settings.skipRows} onChange={(event) => set({ skipRows: Math.min(MAX_SKIP, Math.max(0, Math.floor(Number(event.target.value)) || 0)) })} />
      </div>
      <label className="rec-check"><input type="checkbox" checked={settings.hasHeader} onChange={(event) => set({ hasHeader: event.target.checked, columns: { date: '', amount: '', debit: '', credit: '', description: '', fitid: '' } })} />{t('ui.reconcile.format.header')}</label>
      <div className="border-t border-line pt-4">
        <div className="flex flex-wrap items-end gap-2">
          <Field label={t('ui.reconcile.format.name')} hint={t('ui.reconcile.format.nameHint')} className="flex-1 basis-48" autoComplete="off" maxLength={60} value={name} onChange={(event) => { setName(event.target.value); setError(''); }} onKeyDown={(event) => { if (event.key === 'Enter') { event.preventDefault(); void save(); } }} />
        </div>
        {error && <Note tone="bad" role="alert" className="mt-3">{error}</Note>}
        <div className="mt-3 flex flex-wrap gap-2">
          <Button type="button" variant="outline" loading={busy === 'save'} disabled={!!issue} onClick={() => void save()}>{t('ui.reconcile.format.save')}</Button>
          {using && <Button type="button" variant="ghost" onClick={() => setAsking(true)}>{t('ui.reconcile.format.delete')}</Button>}
        </div>
      </div>
      <Presence>{asking && using && (
        <Dialog open onOpenChange={(open) => { if (!open && !busy) setAsking(false); }}>
          <DialogContent>
            <DialogHeader>
              <DialogTitle>{t('ui.reconcile.format.deleteAsk', { name: using.name })}</DialogTitle>
              <DialogDescription>{t('ui.reconcile.format.deleteHint')}</DialogDescription>
            </DialogHeader>
            <DialogFooter>
              <Button type="button" variant="outline" disabled={!!busy} onClick={() => setAsking(false)}>{t('common.cancel')}</Button>
              <Button type="button" variant="danger" loading={busy === 'delete'} onClick={() => void remove()}>{t('ui.reconcile.format.deleteYes')}</Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      )}</Presence>
    </fieldset>
  );
}
