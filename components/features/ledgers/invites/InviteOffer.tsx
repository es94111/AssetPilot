'use client';

import { ChevronRight, Mail } from 'lucide-react';
import Link from 'next/link';
import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { useToast } from '@/components/ui/Toast';
import { fadeOut } from '@/lib/motion';
import { useWhen } from '../../settings/shared/when';
import { useJoin } from './answer';
import { InviteFrame } from './InviteFrame';
import { INVITED_PATH, inviterOf, isSoon, type InviteKey, type JoinedLedger, type JoinProblem, type ReceivedInvite } from './model';

/** 一份還沒回覆的邀請：是誰、哪一本、加入後能做什麼。首頁、帳本頁、從連結打開都是這一張。 */
export function InviteOffer({ invite, by, more = 0, onStart, onLater, onDecline, onProblem, onJoined, ...frame }: {
  invite: ReceivedInvite;
  /** 用識別碼還是信裡的權杖回覆。 */
  by: InviteKey;
  /** 還有幾個沒有展開。 */
  more?: number;
  onStart?: () => void;
  /** 給了才有「晚點再說」。 */
  onLater?: () => void;
  onDecline: () => void;
  onProblem: (problem: JoinProblem) => void;
  onJoined: (ledger: JoinedLedger) => void;
  focus?: boolean; late?: boolean; first?: boolean;
}) {
  const { t } = useT();
  const tj = (key: string, vars?: Record<string, string | number>) => t(`ui.ledgers.join.${key}`, vars);
  const { until } = useWhen();
  const toast = useToast();
  const { join, joined, busy, error } = useJoin({ onProblem, onJoined });
  const [leaving, setLeaving] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  const wait = busy || leaving;
  const later = async () => {
    setLeaving(true);
    await fadeOut(box.current?.closest('section'));
    onLater?.();
    toast(tj('laterDone'), 'success');
  };
  return (
    <InviteFrame
      icon={Mail} title={tj('from', { name: inviterOf(invite), ledger: invite.ledgerName })} detail={invite.inviterName && invite.inviterEmail} error={error}
      data-invite="offer" data-invite-id={invite.id} data-move={`invite:${invite.id}`} inert={leaving} {...frame}
      actions={(
        <>
          <Button type="button" variant="secondary" loading={busy && !joined} done={joined} disabled={leaving} onClick={() => { onStart?.(); void join(by, invite.id); }}>{tj('accept')}</Button>
          {onLater && <Button type="button" variant="outline" disabled={wait} onClick={later}>{tj('later')}</Button>}
          <Button type="button" variant="ghost" disabled={wait} aria-label={tj('declineName', { ledger: invite.ledgerName })} onClick={onDecline}>{tj('decline')}</Button>
          {/* 手機放不下時自成一列，不要孤零零掉在角落。 */}
          {more > 0 && (
            <Link href={INVITED_PATH} className="type-body -mb-3 flex min-h-12 basis-full items-center justify-between gap-0.5 border-t border-line font-semibold text-accent-text hover:underline hover:underline-offset-4 tablet:ms-auto tablet:mb-0 tablet:basis-auto tablet:border-0">
              {tj('more', { count: more })}<ChevronRight aria-hidden="true" className="size-4" />
            </Link>
          )}
        </>
      )}
    >
      <p ref={box} className="font-medium text-text">{tj(invite.role === 'viewer' ? 'canViewer' : 'canEditor')}</p>
      <p>{tj('seen')}</p>
      <p className="type-sub">{isSoon(invite.expiresAt, Date.now()) ? <span className="font-semibold text-text">{tj('soon', { when: until(invite.expiresAt) })}</span> : tj('until', { when: until(invite.expiresAt) })}</p>
    </InviteFrame>
  );
}
