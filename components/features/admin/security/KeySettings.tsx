'use client';

import { useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Field } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import { send, useAction } from '../api';
import { API, PURPOSES, type KeyStatus, type Purpose } from '../data';
import { Check, ConfirmDialog, Failure, Loaded, Note, Panel, SaveBar } from '../parts';
import { useAdminTime } from '../time';
import type { useFresh } from '../useFresh';
import { keyBody, keyForm, needsBackup, newlyOn, wrongDays, wrongInstances, type KeyDraft } from './keyPlan';
import { useKeyWords } from './Keys';

/** 自動輪替的設定。第一次打開某一種之前，要確認備份，也要再看一次會發生什麼。 */
export function KeySettings({ status }: { status: ReturnType<typeof useFresh<KeyStatus>> }) {
  const { t } = useT();
  const { when } = useAdminTime();
  const { explain } = useKeyWords();
  const show = useToast();
  const [draft, setDraft] = useState<KeyDraft>({});
  const [checked, setChecked] = useState(false);
  const [asking, setAsking] = useState(false);
  const { busy, failure, run, clear } = useAction(status.reload);
  const locked = !!busy, dirty = Object.keys(draft).length > 0;
  const set = (patch: KeyDraft) => { clear(); setDraft((before) => ({ ...before, ...patch })); };
  const plan = (purpose: Purpose, patch: { enabled?: boolean; days?: string }) => set({ plans: { ...draft.plans, [purpose]: { ...draft.plans?.[purpose], ...patch } } });

  return (
    <Panel title={t('ui.admin.keys.settings')} hint={t('ui.admin.keys.settingsHint')}>
      <Loaded from={status} lines={5}>
        {(data) => {
          const form = keyForm(data, draft);
          const wrong = wrongInstances(form) || PURPOSES.some((purpose) => wrongDays(form, purpose));
          const blocked = needsBackup(form, data), opening = newlyOn(form, data);
          const save = () => run('save', async () => {
            const reply = await send('PUT', API.keys, keyBody(form)).catch((error) => { throw explain(error); });
            if (reply.status) status.apply(reply.status);
            setDraft({});
            setChecked(false);
            setAsking(false);
            show(t('ui.admin.act.saved'), 'success');
          });
          const submit = (event: FormEvent) => {
            event.preventDefault();
            setChecked(true);
            if (wrong || blocked || locked) return;
            if (opening.length) setAsking(true); else void save();
          };
          if (!data.keyringEnabled) return <Note>{t('ui.admin.keys.settingsOff')}</Note>;
          return (
            <form onSubmit={submit} noValidate aria-busy={locked} className="grid gap-4">
              <ul>
                {PURPOSES.map((purpose) => {
                  const name = t(`ui.admin.keys.purpose.${purpose}`);
                  return (
                    <li key={purpose} className="flex flex-wrap items-center justify-between gap-x-6 border-t border-line py-2 first:border-t-0">
                      <Check label={t('ui.admin.keys.auto', { name })} checked={form.plans[purpose].enabled} disabled={locked} onChange={(enabled) => plan(purpose, { enabled })} />
                      <Field
                        className="w-full max-w-56" label={t('ui.admin.keys.days', { name })} inputMode="numeric" autoComplete="off" suffix={t('ui.admin.keys.day')} disabled={locked} value={form.plans[purpose].days}
                        onChange={(event) => plan(purpose, { days: event.target.value })} error={checked && wrongDays(form, purpose) ? t('ui.admin.keys.wrongDays') : undefined}
                      />
                    </li>
                  );
                })}
              </ul>
              <Field
                className="max-w-80" label={t('ui.admin.keys.expected')} hint={t('ui.admin.keys.expectedHint')} inputMode="numeric" autoComplete="off" disabled={locked} value={form.instances}
                onChange={(event) => set({ instances: event.target.value })} error={checked && wrongInstances(form) ? t('ui.admin.keys.wrongInstances') : undefined}
              />
              {data.backupConfirmedAt
                ? <Note tone="good">{t('ui.admin.keys.backupDone', { time: when(data.backupConfirmedAt) })}</Note>
                : <Check label={t('ui.admin.keys.confirmBackup')} hint={t('ui.admin.keys.confirmBackupHint')} checked={form.backup} disabled={locked} onChange={(backup) => set({ backup })} />}
              {checked && blocked && <Note tone="warn" role="alert">{t('ui.admin.keys.codes.BACKUP_NOT_CONFIRMED')}</Note>}
              {!asking && <Failure failure={failure?.text} />}
              <SaveBar dirty={dirty} busy={locked} onReset={() => { clear(); setDraft({}); setChecked(false); }} />
              <Presence>{asking && (
                <ConfirmDialog
                  title={t('ui.admin.keys.openAsk')} description={t('ui.admin.keys.openHint')} danger={false} busy={locked} failure={failure?.text} action={t('ui.admin.keys.openGo')} onClose={() => setAsking(false)} onConfirm={save}
                  subject={<ul>{opening.map((purpose) => <li key={purpose}>{t('ui.admin.keys.openItem', { name: t(`ui.admin.keys.purpose.${purpose}`), days: form.plans[purpose].days })}</li>)}</ul>}
                  effects={[t('ui.admin.keys.openWait'), t('ui.admin.keys.openRewrite'), t('ui.admin.keys.openKeep')]}
                />
              )}</Presence>
            </form>
          );
        }}
      </Loaded>
    </Panel>
  );
}
