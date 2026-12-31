'use client';

import { UserRoundCheck, Users, X } from 'lucide-react';
import Link from 'next/link';
import { useLayoutEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { FADE_IN, fadeOut, play } from '@/lib/motion';
import { focusIfLost } from '../../plan/parts';
import { useActiveLedger } from '../LedgerSwitcher';
import { useDecline } from './answer';
import { InviteFrame } from './InviteFrame';
import { InviteNote } from './InviteNote';
import { InviteOffer } from './InviteOffer';
import { useInvites } from './InvitesProvider';
import { FIRST_INVITE, HOME_TODO, INVITED_PATH, joinerOf, joinKey, type JoinedLedger, type JoinProblem, type ReceivedInvite, type RecentJoin } from './model';
import { UnverifiedInvite } from './UnverifiedInvite';

export function HomeCards({ welcome, invite, joins, late, onCloseJoins }: {
  welcome: JoinedLedger | null;
  invite: ReceivedInvite | 'unverified' | null;
  joins: readonly RecentJoin[];
  late: boolean;
  onCloseJoins: () => void;
}) {
  const { list, later, hold, drop } = useInvites();
  const { ask, dialog } = useDecline();
  // 按了加入才發現不能用。說明要留在原地，不能讓卡片自己不見。
  const [problem, setProblem] = useState<{ id: string; state: JoinProblem } | null>(null);
  /** 等回應時去做了別的事，所以加入以後留在原地的那一本。 */
  const [landed, setLanded] = useState<JoinedLedger | null>(null);
  const putAway = (shown?: ReceivedInvite) => { later(shown); focusIfLost(HOME_TODO); };
  return (
    <>
      {welcome && <Welcome ledger={welcome} />}
      {invite === 'unverified' && !landed && <UnverifiedInvite first late={late} onLater={() => putAway()} />}
      {landed && <InviteNote first focus state="already" joined={landed} returnTo={INVITED_PATH} onClose={() => { setLanded(null); focusIfLost(HOME_TODO); }} />}
      {invite && invite !== 'unverified' && !landed && (problem?.id === invite.id
        ? <InviteNote key={`${invite.id}-note`} first focus state={problem.state} returnTo={INVITED_PATH} onClose={() => { setProblem(null); drop(invite.id); focusIfLost(FIRST_INVITE); }} />
        : (
          <InviteOffer
            key={invite.id} first late={late} invite={invite} by={{ invitationId: invite.id }} more={list.length - 1}
            onStart={() => hold(invite)} onLater={() => putAway(invite)} onProblem={(state) => setProblem({ id: invite.id, state })} onJoined={setLanded}
            onDecline={() => ask(invite, { invitationId: invite.id }, () => drop(invite.id), FIRST_INVITE)}
          />
        ))}
      {joins.length > 0 && <Joins joins={joins} late={late} onClose={onCloseJoins} />}
      {dialog}
    </>
  );
}

/** 剛加入：現在看的是哪一本、記的帳會放到哪裡。最容易出的錯，是把自己的帳記進共用帳本。 */
function Welcome({ ledger }: { ledger: JoinedLedger }) {
  const { t } = useT();
  const tw = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.welcome.${key}`, vars);
  const { ledgers, readOnly, selectLedger } = useActiveLedger();
  const { closeJoined } = useInvites();
  const { quickAdd } = useShell();
  const box = useRef<HTMLParagraphElement>(null);
  const current = ledgers.find(({ id }) => id === ledger.ledgerId), personal = ledgers.find(({ isPersonal }) => isPersonal);
  const close = async () => {
    await fadeOut(box.current?.closest('section'));
    closeJoined();
    focusIfLost('main-content');
  };
  return (
    <InviteFrame
      icon={Users} title={tw('title', { ledger: current?.name ?? ledger.ledgerName })} focus onClose={close} data-invite="welcome" data-move="invite:welcome"
      actions={(
        <>
          {!readOnly && <Button type="button" variant="secondary" onClick={() => { closeJoined(); quickAdd(); }}>{t('ui.shell.add')}</Button>}
          <Link href="/settings/ledgers" className={buttonVariants({ variant: 'outline' })}>{tw('members')}</Link>
          {personal && <Button type="button" variant="ghost" onClick={() => { closeJoined(); selectLedger(personal.id); }}>{t('ui.shell.toPersonal')}</Button>}
        </>
      )}
    >
      <p ref={box}>{tw(readOnly ? 'viewer' : 'editor')}</p>
    </InviteFrame>
  );
}

/** 一次最多列幾個人，其他的到帳本頁看。 */
const MOST = 3;

function Joins({ joins, late, onClose }: { joins: readonly RecentJoin[]; late: boolean; onClose: () => void }) {
  const { t } = useT();
  const box = useRef<HTMLUListElement>(null);
  useLayoutEffect(() => { if (late) play(box.current?.closest('section'), FADE_IN, { id: 'invite' }); }, []); // eslint-disable-line react-hooks/exhaustive-deps -- 只在出現的那一刻
  const close = async () => { await fadeOut(box.current?.closest('section')); onClose(); focusIfLost('main-content'); };
  return (
    <Card padded={false} data-invite="joins" data-move="invite:joins">
      <div className="flex items-center pe-1.5 tablet:pe-2.5 desktop:pe-3.5">
        <ul ref={box} className="min-w-0 flex-1 divide-y divide-line">
          {joins.slice(0, MOST).map((join) => (
            <li key={joinKey(join)}>
              <Link href={`/settings/ledgers?ledger=${encodeURIComponent(join.ledgerId)}`} className="group/join flex min-h-13 items-center gap-x-3 px-4 py-2 focus-visible:-outline-offset-2 tablet:px-5 desktop:px-6">
                <UserRoundCheck aria-hidden="true" strokeWidth={1.75} className="size-[1.375rem] shrink-0 text-text2" />
                <span className="type-row min-w-0 flex-1 group-hover/join:underline group-hover/join:underline-offset-4 [overflow-wrap:anywhere]">{t('ui.ledgers.memberJoined', { name: joinerOf(join), ledger: join.ledgerName })}</span>
              </Link>
            </li>
          ))}
        </ul>
        <IconButton label={t('common.close')} icon={<X />} onClick={close} />
      </div>
    </Card>
  );
}
