'use client';

import { MailCheck, MailQuestionMark, MailX, WifiOff } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button } from '@/components/ui/button';
import { useToast } from '@/components/ui/Toast';
import { signOut } from '@/lib/signOut';
import { copyText } from '../../settings/connect/copy';
import { useAct } from '../../settings/shared/act';
import { useWhen } from '../../settings/shared/when';
import { useActiveLedger } from '../LedgerSwitcher';
import { InviteFrame } from './InviteFrame';
import { inviterOf, isRelay, type InvitePreview, type LinkState } from './model';

/** none 是從擁有者傳的網址來，但這個帳號沒有邀請。 */
export type NoteState = Exclude<LinkState, 'offer' | 'legacy'> | 'none';

const ICONS = {
  already: MailCheck, wrong: MailQuestionMark, none: MailQuestionMark, expired: MailX, revoked: MailX, refused: MailX, gone: MailX, broken: MailX, unread: WifiOff,
};

/** 連結打開了，但不能直接加入：說原因，再給走得通的下一步。 */
export function InviteNote({ state, preview, returnTo, onClose, onRetry, ...frame }: {
  state: NoteState;
  /** 是哪一份。只有用受邀的信箱登入時才有名稱。 */
  preview?: InvitePreview | null;
  /** 換帳號登入之後要回到哪裡。 */
  returnTo: string;
  onClose: () => void;
  onRetry?: () => void;
  focus?: boolean; late?: boolean; first?: boolean;
}) {
  const { t } = useT();
  const tj = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.join.${key}`, vars);
  const { when } = useWhen();
  const { openLedger, ledgers } = useActiveLedger();
  const { busy, error, run } = useAct();
  const [leaving, setLeaving] = useState(false);
  const email = useCurrentUser().user?.email ?? '';

  const names = { ledger: preview?.ledgerName ?? '', name: preview ? inviterOf({ inviterName: preview.inviterName ?? '', inviterEmail: preview.inviterEmail ?? '' }) : '' };
  // 同一則訊息之後再點一次，多半是已經加入、想打開來看。
  const mine = state === 'none' ? ledgers.filter((ledger) => ledger.isShared && ledger.role !== 'owner') : [];
  const target = state === 'already' ? preview?.ledgerId : mine.length === 1 ? mine[0].id : undefined;
  const otherAccount = state === 'wrong' || state === 'none';

  const say: Record<NoteState, () => ReactNode> = {
    already: () => tj('already'),
    wrong: () => tj('wrong', { to: preview?.emailHint ?? '', email }),
    none: () => tj('none', { email }),
    expired: () => tj('expired', { ...names, when: preview ? when(preview.expiresAt) : '' }),
    revoked: () => tj('revoked', names),
    refused: () => tj('refused', names),
    gone: () => tj('gone'),
    broken: () => tj('broken'),
    unread: () => tj('unread'),
  };
  /** 換收到信的那個帳號登入，登入後回到同一份邀請，不必回去找信。 */
  const switchAccount = async () => { if (await run(() => signOut(returnTo), t('ui.settings.leave.signOutFailed'))) setLeaving(true); };
  return (
    <InviteFrame
      icon={ICONS[state]} title={tj(state === 'unread' ? 'title' : `${state}Title`)} detail={state === 'already' && names.ledger} error={error}
      data-invite={state} data-move="invite-note" {...frame}
      actions={(
        <>
          {target && <Button type="button" variant="secondary" disabled={busy} onClick={() => openLedger(target)}>{tj('open')}</Button>}
          {onRetry && state === 'unread' && <Button type="button" variant="secondary" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}
          {otherAccount && <Button type="button" variant={target ? 'outline' : 'secondary'} loading={busy || leaving} onClick={switchAccount}>{tj('switch')}</Button>}
          {otherAccount && !mine.length && email && <CopyMine email={email} disabled={busy || leaving} />}
          <Button type="button" variant={otherAccount ? 'ghost' : 'outline'} disabled={busy || leaving} onClick={onClose}>{tj('close')}</Button>
        </>
      )}
    >
      {mine.length > 0 && <p className="text-text">{tj('noneIn', { ledger: mine.map(({ name }) => name).join('」、「') })}</p>}
      <p>{say[state]()}</p>
      {otherAccount && isRelay(email) && <p>{tj('relay')}</p>}
      {otherAccount && !mine.length && <p>{tj('wrongAsk')}</p>}
    </InviteFrame>
  );
}

/** 請對方改邀請現在這個信箱時，直接複製起來傳給他。 */
function CopyMine({ email, disabled }: { email: string; disabled: boolean }) {
  const { t } = useT();
  const toast = useToast();
  const copy = async () => {
    const done = await copyText(email);
    toast(done ? t('ui.ledgers.share.copied') : email, done ? 'success' : 'info', done ? undefined : 0);
  };
  return <Button type="button" variant="outline" disabled={disabled} onClick={copy}>{t('ui.ledgers.join.copyMine')}</Button>;
}
