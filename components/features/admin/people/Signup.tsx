'use client';

import { useState, type FormEvent } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { TextareaField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import type { SectionProps } from '../AdminClient';
import { API, type Login, type Settings } from '../data';
import { Check, ConfirmDialog, Failure, Loaded, Note, Panel, SaveBar, Values } from '../parts';
import { useAdminTime } from '../time';
import { useSettings } from '../useSettings';
import { locksOut, parseList, wrongEmails, wrongIps } from './registration';

/** 誰可以註冊、管理員可以從哪裡進來。 */
export function SignupSection({ canWrite }: SectionProps) {
  return <><Registration canWrite={canWrite} /><Addresses canWrite={canWrite} /></>;
}

/** 現在誰可以註冊。有限制時，也要說收到帳本邀請的人是例外。 */
function useRuleText() {
  const { t } = useT();
  return ({ allowedRegistrationEmails: { length: count }, publicRegistration: open, invitedRegistration: invited }: Settings) => {
    if (open && !count) return t('ui.admin.signup.nowOpen');
    const rule = count ? t('ui.admin.signup.nowList', { count }) : t('ui.admin.signup.nowClosed');
    return invited === 'none' ? rule : rule + t(invited === 'member' ? 'ui.admin.signup.invitedMember' : 'ui.admin.signup.invitedAdmin');
  };
}

const Lines = ({ items, empty }: { items: string[]; empty: string }) => (items.length ? <span className="grid">{items.map((item) => <span key={item}>{item}</span>)}</span> : empty);

function Registration({ canWrite }: { canWrite: boolean }) {
  const { t } = useT();
  const rule = useRuleText();
  const { saved, draft, dirty, busy, failure, set, reset, save } = useSettings<{ open: boolean; emails: string }>((now, before) => ({
    publicRegistration: now.open ?? before.publicRegistration, allowedRegistrationEmails: now.emails === undefined ? before.allowedRegistrationEmails : parseList(now.emails),
  }));
  const [checked, setChecked] = useState(false);
  const list = draft.emails === undefined ? [] : parseList(draft.emails), wrong = wrongEmails(list);
  const submit = (event: FormEvent) => { event.preventDefault(); setChecked(true); if (!wrong.length && !busy) void save(); };
  return (
    <Panel title={t('ui.admin.signup.title')} hint={t('ui.admin.signup.hint')}>
      <Loaded from={saved}>
        {(settings) => (!canWrite ? (
          <Values items={[
            { label: t('ui.admin.signup.now'), value: rule(settings) },
            { label: t('ui.admin.signup.open'), value: t(settings.publicRegistration ? 'ui.admin.on' : 'ui.admin.off') },
            { label: t('ui.admin.signup.emails'), value: <Lines items={settings.allowedRegistrationEmails} empty={t('ui.admin.signup.noList')} /> },
          ]} />
        ) : (
          <form onSubmit={submit} noValidate aria-busy={busy} className="grid gap-4">
            <Note tone={settings.publicRegistration && !settings.allowedRegistrationEmails.length ? 'warn' : 'info'}><b className="font-semibold">{t('ui.admin.signup.now')}：</b>{rule(settings)}</Note>
            <Check label={t('ui.admin.signup.open')} hint={t('ui.admin.signup.openHint')} disabled={busy} checked={draft.open ?? settings.publicRegistration} onChange={(open) => set({ open })} />
            <TextareaField
              label={t('ui.admin.signup.emails')} hint={t('ui.admin.signup.emailsHint')} rows={5} disabled={busy} autoCapitalize="none" spellCheck={false}
              value={draft.emails ?? settings.allowedRegistrationEmails.join('\n')} onChange={(event) => set({ emails: event.target.value })}
              error={checked && wrong.length ? t('ui.admin.signup.wrongEmails', { items: wrong.slice(0, 3).join('、') }) : undefined}
            />
            <Failure failure={failure} />
            <SaveBar dirty={dirty} busy={busy} onReset={reset} />
          </form>
        ))}
      </Loaded>
    </Panel>
  );
}

function Addresses({ canWrite }: { canWrite: boolean }) {
  const { t } = useT();
  const { when } = useAdminTime();
  const mine = useHomeData<{ logs: Login[] }>(API.ownLogins).data?.logs[0];
  const { saved, draft, dirty, busy, failure, set, reset, save } = useSettings<{ ips: string }>((now, before) => ({ adminIpAllowlist: now.ips === undefined ? before.adminIpAllowlist : parseList(now.ips) }));
  const [checked, setChecked] = useState(false);
  const [asking, setAsking] = useState(false);
  const list = draft.ips === undefined ? saved.data?.adminIpAllowlist ?? [] : parseList(draft.ips), wrong = wrongIps(list);
  const submit = (event: FormEvent) => {
    event.preventDefault();
    setChecked(true);
    if (wrong.length || busy) return;
    if (locksOut(list, mine?.ipAddress ?? '')) setAsking(true);
    else void save();
  };
  return (
    <Panel title={t('ui.admin.signup.ipTitle')} hint={t('ui.admin.signup.ipHint')}>
      <Loaded from={saved} lines={2}>
        {(settings) => (!canWrite ? <Values items={[{ label: t('ui.admin.signup.ips'), value: <Lines items={settings.adminIpAllowlist} empty={t('ui.admin.signup.noIps')} /> }]} /> : (
          <form onSubmit={submit} noValidate aria-busy={busy} className="grid gap-4">
            {mine && <Note>{t('ui.admin.signup.yourIp', { ip: mine.ipAddress, time: when(mine.loginAt) })}</Note>}
            <TextareaField
              label={t('ui.admin.signup.ips')} hint={t('ui.admin.signup.ipsHint')} rows={3} disabled={busy} autoCapitalize="none" spellCheck={false}
              value={draft.ips ?? settings.adminIpAllowlist.join('\n')} onChange={(event) => set({ ips: event.target.value })}
              error={checked && wrong.length ? t('ui.admin.signup.wrongIps', { items: wrong.slice(0, 3).join('、') }) : undefined}
            />
            {!asking && <Failure failure={failure} />}
            <SaveBar dirty={dirty} busy={busy} onReset={reset} />
          </form>
        ))}
      </Loaded>
      <Presence>{asking && (
        <ConfirmDialog
          title={t('ui.admin.signup.lockTitle')} description={t('ui.admin.signup.lockHint')} subject={<Lines items={list} empty="" />}
          effects={[t('ui.admin.signup.lockAll'), t(mine ? 'ui.admin.signup.lockYou' : 'ui.admin.signup.lockUnknown', { ip: mine?.ipAddress ?? '' }), t('ui.admin.signup.lockFix')]}
          action={t('ui.admin.signup.lockGo')} busy={busy} failure={failure} onClose={() => setAsking(false)} onConfirm={() => void save().then((ok) => { if (ok) setAsking(false); })}
        />
      )}</Presence>
    </Panel>
  );
}
