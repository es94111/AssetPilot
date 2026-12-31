'use client';

import { Mail } from 'lucide-react';
import { useEffect, useId, useLayoutEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { FADE_IN, play } from '@/lib/motion';
import { Notice, useLast } from '../../plan/parts';
import { StepUpError } from '../../settings/Reauth';
import { send, useAct } from '../../settings/shared/act';
import { EditSheet } from '../../settings/shared/EditSheet';
import { ledgerUrl, memberName, type Invitation, type Ledger, type Member, type Role } from './model';
import { ShareInvite } from './ShareInvite';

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

/** 建立一本共用帳本，伺服器會先放好常用分類和「現金」帳戶。 */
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

/** 今天寄給這個信箱太多次了，要明天再寄。 */
const isTooSoon = (reason: unknown) => reason instanceof ApiResponseError && reason.code === 'invitation_too_soon';

/** 建立邀請並寄信。mailed 是 false 時信沒有寄出，但邀請有效，對方登入就看得到。連結只會出現在信裡，這裡拿不到。 */
async function sendInvite(ledgerId: string, email: string, role: Grant): Promise<{ email: string; mailed: boolean }> {
  const reply = await send('POST', ledgerUrl(ledgerId, '/members'), { email, role });
  return { email: reply.email ?? email, mailed: reply.mailed !== false };
}

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/** 邀請成員：先填信箱和權限，寄出以後同一個面板換成「跟對方說一聲」。 */
export function InviteSheet({ ledger, waiting, initial, open, onClose, onSent }: {
  ledger: Ledger;
  /** 還有效的邀請寄給了哪些信箱。 */
  waiting: readonly string[];
  /** 再邀請一次時先填好。 */
  initial?: { email: string; role: Grant };
  open: boolean; onClose: () => void; onSent: () => void;
}) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.${key}`, vars);
  const act = useAct(onSent);
  const id = useId();
  const body = useRef<HTMLDivElement>(null), share = useRef<HTMLDivElement>(null);
  const [email, setEmail] = useState(initial?.email ?? '');
  const [role, setRole] = useState<Grant>(initial?.role ?? 'editor');
  const [bad, setBad] = useState(false);
  /** 信不能再寄，但之前那一份還有效，可以自己把文字傳給對方。 */
  const [stuck, setStuck] = useState('');
  const [sent, setSent] = useState<{ email: string; mailed: boolean } | null>(null);
  const close = () => { if (!act.busy) { act.clear(); onClose(); } };

  // 內容整個換掉，焦點放回面板，報讀軟體才會念出新的標題。面板比螢幕長一點，不能讓瀏覽器為了它捲動。
  useLayoutEffect(() => {
    if (!sent) return;
    play(body.current, FADE_IN, { id: 'step' });
    body.current?.closest<HTMLElement>('[role="dialog"]')?.focus({ preventScroll: true });
  }, [sent]);
  // 手機上文字在表單下面，要看得到。
  useEffect(() => { if (stuck) share.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); }, [stuck]);

  const save = async () => {
    const to = email.trim();
    if (!EMAIL.test(to)) return setBad(true);
    setStuck('');
    let reply = { email: to, mailed: true };
    const done = await act.run(async () => {
      try {
        reply = await sendInvite(ledger.id, to, role);
      } catch (reason) {
        if (!isTooSoon(reason) || !waiting.includes(to.toLowerCase())) throw reason;
        setStuck(to);
        throw new Error(tl('inviteTooSoon'));
      }
    }, tl('inviteUnsure'));
    if (!done) return;
    setSent(reply);
    onSent();
  };
  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next) close(); }}
      title={tl(sent ? 'sentTitle' : 'invite')} description={sent ? tl(sent.mailed ? 'sentBody' : 'sentNoMail', { email: sent.email }) : tl('inviteBody')}
      footer={sent ? <Button type="button" variant="outline" onClick={close}>{tl('share.done')}</Button> : (
        <>
          <Button type="button" variant="outline" disabled={act.busy} onClick={close}>{t('common.cancel')}</Button>
          <Button type="submit" form={id} loading={act.busy} disabled={Boolean(stuck)}>{act.error && !stuck ? t('ui.core.tryAgain') : tl('inviteSend')}</Button>
        </>
      )}
    >
      <div ref={body}>
        {sent ? <ShareInvite ledger={ledger.name} email={sent.email} /> : (
          <form id={id} noValidate className="grid gap-4" onSubmit={(event) => { event.preventDefault(); if (!act.busy) void save(); }}>
            <fieldset disabled={act.busy} className="grid min-w-0 gap-4">
              <Field
                type="email" inputMode="email" autoComplete="off" autoCapitalize="none" spellCheck={false} label={tl('inviteEmail')} value={email} error={bad ? tl('inviteNeeded') : undefined}
                onChange={(event) => { setEmail(event.target.value); setBad(false); setStuck(''); act.clear(); }}
              />
              <RolePicker value={role} onChange={setRole} />
              <p className="type-body text-pretty text-text2">{tl('canSee')}</p>
            </fieldset>
            <StepUpError flush error={act.error} />
          </form>
        )}
        {stuck && !sent && <div ref={share} className="mt-4"><ShareInvite ledger={ledger.name} email={stuck} /></div>}
      </div>
    </Sheet>
  );
}

/** 等很久還沒加入：再傳一次文字，或再寄一次信。 */
export function RemindSheet({ ledger, item, onClose, onSent }: { ledger: Ledger; item: Invitation | null; onClose: () => void; onSent: () => void }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.${key}`, vars);
  const shown = useLast(item);
  const act = useAct(onSent);
  const [mailed, setMailed] = useState<{ to: string; mailed: boolean } | null>(null);
  if (!shown) return null;
  const { email, role } = shown;
  const close = () => { if (!act.busy) { act.clear(); setMailed(null); onClose(); } };
  const mail = async () => {
    setMailed(null);
    let reply = { email, mailed: true };
    const done = await act.run(async () => {
      try { reply = await sendInvite(ledger.id, email, role); } catch (reason) { throw isTooSoon(reason) ? new Error(tl('inviteTooSoon')) : reason; }
    }, tl('inviteUnsure'));
    if (!done) return;
    setMailed({ to: email, mailed: reply.mailed });
    onSent();
  };
  const result = mailed?.to === email ? mailed : null;
  return (
    <Sheet
      open={item !== null} onOpenChange={(next) => { if (!next) close(); }} title={tl('share.title')} description={tl('share.body', { email })}
      footer={<Button type="button" variant="outline" disabled={act.busy} onClick={close}>{tl('share.done')}</Button>}
    >
      <ShareInvite key={shown.id} ledger={ledger.name} email={email} />
      <div className="mt-4 grid justify-items-start gap-3 border-t border-line pt-4">
        <Button type="button" variant="outline" loading={act.busy} onClick={mail}><Mail aria-hidden="true" strokeWidth={1.75} />{tl('share.mail')}</Button>
        <p role="status" className="type-body font-medium empty:hidden">{result?.mailed ? tl('inviteSent', { email }) : ''}</p>
        {result && !result.mailed && <Notice role="alert">{tl('sentNoMail', { email })}</Notice>}
        <StepUpError flush error={act.error} />
      </div>
    </Sheet>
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
