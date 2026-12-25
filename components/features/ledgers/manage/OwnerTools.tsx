'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import type { useHomeData } from '../../home/useHomeData';
import { Notice } from '../../plan/parts';
import { send } from '../../settings/shared/act';
import type { Confirmation } from '../../settings/shared/Confirm';
import { Group } from '../../settings/shared/list';
import { useWhen } from '../../settings/shared/when';
import { ApiResponseError } from '@/lib/clientApi';
import { ledgerUrl, memberName, tellAudit, type AuditEntry, type Invitation, type Member } from './model';
import { sendInvite } from './sheets';

type Feed<T> = ReturnType<typeof useHomeData<T>>;

function Unread({ text, onRetry }: { text: string; onRetry: () => void }) {
  const { t } = useT();
  return <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}>{text}</Notice>;
}

/** 還沒接受的邀請：什麼時候到期、重寄、收回。 */
export function Pending({ ledgerId, feed, onConfirm }: { ledgerId: string; feed: Feed<Invitation[]>; onConfirm: (item: Confirmation) => void }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string | number>) => t(`ui.ledgers.${key}`, vars);
  const { when } = useWhen();
  const items = feed.data;
  const resend = (item: Invitation) => onConfirm({
    title: tl('resendTitle'), name: item.email, detail: tl(`does.${item.role}`), action: tl('resend'), effects: [tl('resendNew'), tl('resendOld')],
    run: () => sendInvite(ledgerId, item.email, item.role, tl('inviteMailDown')), unsure: tl('inviteUnsure'),
    done: tl('inviteSent', { email: item.email }), onDone: feed.reload, onUnsure: feed.reload,
  });
  const revoke = (item: Invitation) => onConfirm({
    title: tl('revokeTitle'), name: item.email, action: tl('revoke'), danger: true, effects: [tl('revokeEffect'), tl('revokeAgain')],
    // 已經不在的當成收回了；對方剛好加入時，重新讀取就看得到。
    run: () => send('DELETE', ledgerUrl(ledgerId, '/invitations'), { invitationId: item.id }).catch((reason) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
    done: tl('revoked'), onDone: feed.reload, onUnsure: feed.reload, focusAfter: 'ledger-pending',
  });
  return (
    <Group
      id="ledger-pending" title={tl('pending')} hint={items ? tl('pendingHint') : undefined}
      foot={!items ? (feed.error ? <Unread text={tl('pendingUnread')} onRetry={feed.reload} /> : <SkeletonRows count={1} />) : !items.length && <p className="type-body text-text2">{tl('pendingNone')}</p>}
    >
      {items?.length ? items.map((item) => (
        <li key={item.id}>
          <Row
            title={item.email} detail={tl('expires', { role: tl(`role.${item.role}`), when: when(item.expiresAt) })}
            amount={(
              <span className="flex flex-wrap justify-end gap-2">
                <Button type="button" variant="outline" size="sm" aria-label={tl('resendName', { email: item.email })} onClick={() => resend(item)}>{tl('resend')}</Button>
                <Button type="button" variant="outline" size="sm" aria-label={tl('revokeName', { email: item.email })} onClick={() => revoke(item)}>{tl('revoke')}</Button>
              </span>
            )}
          />
        </li>
      )) : undefined}
    </Group>
  );
}

const FIRST = 5;

/** 誰在什麼時候做了什麼。 */
export function AuditLog({ feed, members }: { feed: Feed<AuditEntry[]>; members: Member[] }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string | number>) => t(`ui.ledgers.${key}`, vars);
  const { when } = useWhen();
  const [all, setAll] = useState(false);
  const items = feed.data;
  const nameOf = (id: string, email?: string) => {
    const member = members.find((one) => one.id === id);
    return member ? memberName(member) : email || tl('logSomeone');
  };
  const tell = (entry: AuditEntry) => {
    const { key, what, role, email, member, name } = tellAudit(entry);
    return tl(`act.${key}`, { what: what ? tl(`what.${what}`) : '', role: role ? tl(`role.${role}`) : '', email: email ?? '', name: member ? nameOf(member, email) : name ?? '' });
  };
  return (
    <Group
      id="ledger-log" title={tl('log')} hint={items?.length ? tl('logHint', { count: items.length }) : undefined}
      foot={!items ? (feed.error ? <Unread text={tl('logUnread')} onRetry={feed.reload} /> : <SkeletonRows count={2} />)
        : !items.length ? <p className="type-body text-text2">{tl('logNone')}</p>
          : items.length > FIRST && <Button type="button" variant="ghost" className="-ms-4 justify-self-start text-accent-text" aria-expanded={all} onClick={() => setAll(!all)}>{all ? t('ui.settings.showLess') : t('ui.settings.showAll', { count: items.length })}</Button>}
    >
      {items?.length ? (all ? items : items.slice(0, FIRST)).map((entry) => (
        <li key={entry.id}>
          <Row
            title={tell(entry)}
            detail={<>{nameOf(entry.actorUserId, entry.actorEmail)}・{when(entry.createdAt)}{entry.result !== 'success' && <>・<span className="inline-block font-medium text-warn">{tl(entry.result.startsWith('denied') ? 'logDenied' : 'logFailed')}</span></>}</>}
          />
        </li>
      )) : undefined}
    </Group>
  );
}
