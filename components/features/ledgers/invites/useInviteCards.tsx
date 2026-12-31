'use client';

import { useState } from 'react';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { focusIfLost } from '../../plan/parts';
import { useDecline } from './answer';
import { InviteNote, type NoteState } from './InviteNote';
import { InviteOffer } from './InviteOffer';
import { useInvites } from './InvitesProvider';
import { LinkInvite, ReadingInvite } from './LinkInvite';
import { FIRST_INVITE, INVITED_PATH, type InviteKey, type JoinedLedger, type JoinProblem, type ReceivedInvite } from './model';
import { UnverifiedInvite } from './UnverifiedInvite';

/** 信箱還沒證明時，收起來的是整張說明，沒有識別碼。 */
const UNVERIFIED = 'unverified';

/**
 * 「帳本與成員」最上面的邀請。平常打開就列出全部，回覆以後才消失。
 * token 是從信裡的連結打開；asked 是從擁有者傳的網址或「看邀請」來的，沒有邀請時要說明，不能什麼都不顯示。
 */
export function useInviteCards({ token, broken, asked, late, listId, onClose }: {
  token: string; broken: boolean; asked: boolean;
  /** 這一頁的內容已經出現了。 */
  late: boolean;
  /** 邀請都回覆完以後，焦點放到這個元素（id）。 */
  listId: string;
  /** 拿掉網址裡的參數，重新整理或按上一頁才不會又打開。 */
  onClose: () => void;
}) {
  const { list, unverified, status, reload, later, hold, drop } = useInvites();
  const { ask, dialog } = useDecline();
  const { user, error: unknownUser, retry: retryUser } = useCurrentUser();
  /** 連結打開的是清單裡的哪一份。還沒讀到以前先不列清單，同一份才不會出現兩次。 */
  const [linked, setLinked] = useState({ token: '', id: '' });
  // 在這裡按了「晚點再說」的，這次先收起來。再按「看邀請」或下次打開時還在。
  const [hidden, setHidden] = useState<readonly string[]>([]);
  const [problem, setProblem] = useState<{ id: string; state: JoinProblem } | null>(null);
  /** 等回應時去做了別的事，所以加入以後留在原地的那一本。 */
  const [landed, setLanded] = useState<JoinedLedger | null>(null);

  const rows = linked.token !== token && token ? [] : list.filter(({ id }) => (!token || id !== linked.id) && (asked || !hidden.includes(id)));
  // 沒有邀請時要寫出現在是用哪個信箱登入，所以身分也要讀到了才算。
  const missing: NoteState | 'reading' | null = !asked || token || rows.length || unverified || landed ? null
    : status === 'failed' || unknownUser ? 'unread' : status === 'ready' && user ? 'none' : 'reading';
  const retry = () => { reload(); if (unknownUser) retryUser(); };
  const opened = asked && !token && !broken;
  const unproven = unverified > 0 && !token && (asked || !hidden.includes(UNVERIFIED));

  const answered = () => focusIfLost(rows.length > 1 || (token && rows.length) ? FIRST_INVITE : listId);
  const close = () => { onClose(); focusIfLost(rows.length ? FIRST_INVITE : listId); };
  const putAway = (invite?: ReceivedInvite) => {
    later(invite);
    setHidden((old) => [...old, invite?.id ?? UNVERIFIED]);
    onClose();
    answered();
  };
  const decline = (invite: ReceivedInvite, by: InviteKey, fromLink: boolean) => ask(invite, by, () => {
    drop(invite.id);
    if (fromLink || opened) onClose();
  }, rows.length > (fromLink ? 0 : 1) ? FIRST_INVITE : listId);

  const cards = (
    <>
      {token && (
        <LinkInvite
          key={token} token={token} onRead={setLinked} onLater={putAway} onClose={close}
          onDecline={(invite, by) => decline(invite, by, true)}
        />
      )}
      {landed && <InviteNote first={!token && !broken} focus state="already" joined={landed} returnTo={INVITED_PATH} onClose={() => { setLanded(null); close(); }} />}
      {broken && <InviteNote first focus late={late} state="broken" returnTo={INVITED_PATH} onClose={close} />}
      {missing === 'reading' && <ReadingInvite />}
      {missing && missing !== 'reading' && <InviteNote key={missing} first focus late={late} state={missing} returnTo={INVITED_PATH} onClose={close} onRetry={retry} />}
      {rows.map((invite, index) => {
        const first = index === 0 && !token && !broken && !landed;
        const by = { invitationId: invite.id };
        return problem?.id === invite.id
          ? <InviteNote key={`${invite.id}-note`} first={first} focus state={problem.state} returnTo={INVITED_PATH} onClose={() => { setProblem(null); drop(invite.id); answered(); }} />
          : (
            <InviteOffer
              key={invite.id} first={first} focus={first && opened} late={late} invite={invite} by={by}
              onStart={() => hold(invite)} onLater={opened && first ? () => putAway(invite) : undefined}
              onDecline={() => decline(invite, by, false)} onProblem={(state) => setProblem({ id: invite.id, state })} onJoined={setLanded}
            />
          );
      })}
      {unproven && <UnverifiedInvite first={!broken} focus={opened} late={late} onLater={opened ? () => putAway() : undefined} />}
      {dialog}
    </>
  );
  return { cards, version: [token, broken, missing, ...rows.map(({ id }) => id), unproven, landed?.ledgerId].join() };
}
