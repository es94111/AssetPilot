'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { useLast } from '../../plan/parts';
import { send, useAct } from '../../settings/shared/act';
import { EditSheet } from '../../settings/shared/EditSheet';
import { ledgerUrl, memberName, type Ledger, type Member, type Role } from './model';

type Grant = Exclude<Role, 'owner'>;

/** 可編輯或只能看，直接寫出能做什麼。 */
function RolePicker({ value, onChange }: { value: Grant; onChange: (role: Grant) => void }) {
  const { t } = useT();
  return (
    <fieldset className="grid gap-2">
      <legend className="mb-1.5 text-sm leading-5 font-semibold text-text">{t('ui.ledgers.inviteRole')}</legend>
      {(['editor', 'viewer'] as const).map((role) => (
        <label key={role} className="flex min-h-14 cursor-pointer items-center gap-3 rounded-control border border-line-strong px-4 py-2 has-checked:border-accent has-checked:bg-accent-soft has-focus-visible:outline-2 has-focus-visible:outline-focus forced-colors:has-checked:border-[Highlight]">
          <input type="radio" name="ledger-role" value={role} checked={value === role} onChange={() => onChange(role)} className="size-5 shrink-0 accent-(--accent)" />
          <span><span className="type-row block">{t(`ui.ledgers.role.${role}`)}</span><span className="type-sub block text-text2">{t(`ui.ledgers.does.${role}`)}</span></span>
        </label>
      ))}
    </fieldset>
  );
}

/** 建立一本空的共用帳本。 */
export function CreateSheet({ open, onClose, onCreated, onUnsure }: { open: boolean; onClose: () => void; onCreated: (id: string) => void; onUnsure: () => void }) {
  const { t } = useT();
  const tl = (key: string) => t(`ui.ledgers.${key}`);
  const toast = useToast();
  const act = useAct(onUnsure);
  const [name, setName] = useState('');
  const [missing, setMissing] = useState(false);
  const save = async () => {
    if (!name.trim()) return setMissing(true);
    let id = '';
    if (!await act.run(async () => { ({ id } = await send('POST', '/api/ledgers', { name: name.trim() })); }, tl('createUnsure'))) return;
    toast(tl('created'), 'success');
    onClose();
    onCreated(id);
  };
  return (
    <EditSheet open={open} title={tl('create')} description={tl('createHint')} act={act} submit={tl('createButton')} onClose={onClose} onSubmit={save}>
      <Field label={tl('createName')} hint={tl('createNameHint')} value={name} maxLength={80} autoComplete="off" error={missing ? tl('createNeeded') : undefined} onChange={(event) => { setName(event.target.value); setMissing(false); }} />
    </EditSheet>
  );
}

/** 改名。其他成員看到的名稱也會一起換。 */
export function RenameSheet({ ledger, open, onClose, onChange }: { ledger: Ledger; open: boolean; onClose: () => void; onChange: () => void }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.${key}`, vars);
  const toast = useToast();
  const act = useAct(onChange);
  const [name, setName] = useState(ledger.name);
  const [missing, setMissing] = useState(false);
  const save = async () => {
    const next = name.trim();
    if (!next) return setMissing(true);
    if (next !== ledger.name) {
      if (!await act.run(() => send('PATCH', ledgerUrl(ledger.id), { name: next }))) return;
      toast(tl('renamed', { name: next }), 'success');
      onChange();
    }
    onClose();
  };
  return (
    <EditSheet open={open} title={tl('renameTitle')} description={tl('renameHint')} act={act} onClose={onClose} onSubmit={save}>
      <Field label={tl('createName')} value={name} maxLength={80} autoComplete="off" error={missing ? tl('createNeeded') : undefined} onChange={(event) => { setName(event.target.value); setMissing(false); }} />
    </EditSheet>
  );
}

/** 寄邀請信。連結只會出現在信裡，這裡拿不到。 */
export function sendInvite(ledgerId: string, email: string, role: Grant, mailDown: string) {
  return send('POST', ledgerUrl(ledgerId, '/members'), { email, role }).catch((reason) => {
    // 伺服器明確說寄不出去，邀請也收回了，不是不確定。
    throw reason instanceof ApiResponseError && reason.status === 503 ? new Error(mailDown) : reason;
  });
}

export function InviteSheet({ ledgerId, open, onClose, onSent }: { ledgerId: string; open: boolean; onClose: () => void; onSent: () => void }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.${key}`, vars);
  const toast = useToast();
  const act = useAct(onSent);
  const [email, setEmail] = useState('');
  const [role, setRole] = useState<Grant>('editor');
  const [bad, setBad] = useState(false);
  const save = async () => {
    const to = email.trim();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) return setBad(true);
    if (!await act.run(() => sendInvite(ledgerId, to, role, tl('inviteMailDown')), tl('inviteUnsure'))) return;
    toast(tl('inviteSent', { email: to }), 'success');
    onClose();
    onSent();
  };
  return (
    <EditSheet open={open} title={tl('invite')} description={tl('inviteBody')} act={act} submit={tl('inviteSend')} onClose={onClose} onSubmit={save}>
      <Field type="email" inputMode="email" autoComplete="off" autoCapitalize="none" spellCheck={false} label={tl('inviteEmail')} value={email} error={bad ? tl('inviteNeeded') : undefined} onChange={(event) => { setEmail(event.target.value); setBad(false); }} />
      <RolePicker value={role} onChange={setRole} />
      <p className="type-body text-pretty text-text2">{tl('canSee')}</p>
    </EditSheet>
  );
}

interface MemberProps { ledgerId: string; member: Member | null; onClose: () => void; onChange: () => void; onHand: (member: Member) => void; onRemove: (member: Member) => void }

/** 一位成員：改權限、把帳本交出去、移除。只有擁有者打得開。 */
export function MemberSheet(props: MemberProps) {
  const shown = useLast(props.member);
  return shown && <MemberPanel key={`${shown.id}-${shown.role}`} {...props} shown={shown} />;
}

function MemberPanel({ ledgerId, member, shown, onClose, onChange, onHand, onRemove }: MemberProps & { shown: Member }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.${key}`, vars);
  const toast = useToast();
  const act = useAct(onChange);
  const [role, setRole] = useState<Grant>(shown.role === 'viewer' ? 'viewer' : 'editor');
  const name = memberName(shown);
  const save = async () => {
    if (role !== shown.role) {
      if (!await act.run(() => send('PATCH', ledgerUrl(ledgerId, '/members'), { userId: shown.id, role }))) return;
      toast(tl('roleSaved', { name, role: tl(`role.${role}`) }), 'success');
      onChange();
    }
    onClose();
  };
  return (
    <EditSheet
      open={member !== null} title={name} description={shown.email} act={act} submit={tl('saveRole')} onClose={onClose} onSubmit={save}
      danger={{ label: tl('remove'), onClick: () => { onClose(); onRemove(shown); } }}
    >
      <RolePicker value={role} onChange={setRole} />
      <div className="grid justify-items-start gap-2 border-t border-line pt-4">
        <p className="type-body text-pretty text-text2">{tl('handHint')}</p>
        <Button type="button" variant="outline" onClick={() => { onClose(); onHand(shown); }}>{tl('hand')}</Button>
      </div>
    </EditSheet>
  );
}
