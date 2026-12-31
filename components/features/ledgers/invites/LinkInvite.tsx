'use client';

import { Mail } from 'lucide-react';
import { useCallback, useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Skeleton } from '@/components/ui/Skeleton';
import { useApiData } from '@/hooks/useApiData';
import { send } from '../../settings/shared/act';
import { useJoin } from './answer';
import { InviteFrame } from './InviteFrame';
import { InviteNote } from './InviteNote';
import { InviteOffer } from './InviteOffer';
import { linkProblem, linkState, plainNames, type InviteKey, type InvitePreview, type JoinedLedger, type JoinProblem, type LinkState, type ReceivedInvite } from './model';

/** 讀取中的灰塊，和真正的卡片差不多高。 */
export function ReadingInvite() {
  const { t } = useT();
  return (
    <Card className="desktop:p-6" aria-busy="true" data-invite="reading">
      <span className="sr-only" role="status">{t('ui.ledgers.join.reading')}</span>
      <div className="flex gap-3">
        <Skeleton className="size-10 shrink-0 rounded-control" />
        <div className="grid min-w-0 flex-1 grid-cols-[minmax(0,1fr)] content-start gap-2"><Skeleton className="h-6 w-64" /><Skeleton className="w-40" /><Skeleton className="h-11 w-[min(100%,36rem)]" /></div>
      </div>
      <div className="mt-4 flex flex-wrap gap-2 tablet:ps-[3.25rem]"><Skeleton className="h-11 w-24 rounded-control" /><Skeleton className="h-11 w-24 rounded-control" /></div>
    </Card>
  );
}

/** 從信裡的連結打開。先問伺服器這一份現在怎麼了：能加入就給按鈕，不能就說原因和下一步。 */
export function LinkInvite({ token, onRead, onLater, onDecline, onClose }: {
  token: string;
  /** 讀到了，是清單裡的哪一份。看不出來時 id 是空字串。 */
  onRead: (read: { token: string; id: string }) => void;
  onLater: (invite: ReceivedInvite) => void;
  onDecline: (invite: ReceivedInvite, by: InviteKey) => void;
  onClose: () => void;
}) {
  const load = useCallback((): Promise<InvitePreview> => send('POST', '/api/ledgers/invitations/preview', { token }).then(plainNames<InvitePreview>), [token]);
  const { data, error, reload } = useApiData(load);
  const { user, error: unknownUser, retry: retryUser } = useCurrentUser();
  const [problem, setProblem] = useState<JoinProblem | null>(null);
  /** 等回應時去做了別的事，所以加入以後留在原地的那一本。 */
  const [landed, setLanded] = useState<JoinedLedger | null>(null);
  const known: LinkState | null = landed ? 'already' : problem ?? (data ? linkState(data) : error ? linkProblem(error) : null);
  // 寄給別的信箱時要寫出現在是用哪個信箱登入，身分讀到了才說得清楚。
  const state = known === 'wrong' && !user ? (unknownUser ? 'unread' : null) : known;
  const id = data?.mine ? data.id ?? '' : '', read = state !== null;
  useEffect(() => { if (read) onRead({ token, id }); }, [id, onRead, read, token]);

  if (!state) return <ReadingInvite />;
  const by = { token }, returnTo = `/settings/ledgers?invite=${token}`;
  if (state === 'legacy') return <LegacyInvite by={by} onClose={onClose} onProblem={setProblem} onJoined={setLanded} />;
  if (state !== 'offer') return <InviteNote key={state} first focus state={state} preview={data} joined={landed ?? undefined} returnTo={returnTo} onClose={onClose} onRetry={() => { reload(); if (unknownUser) retryUser(); }} />;
  const invite: ReceivedInvite = {
    id, ledgerName: data!.ledgerName ?? '', role: data!.role ?? 'viewer', inviterName: data!.inviterName ?? '', inviterEmail: data!.inviterEmail ?? '', expiresAt: data!.expiresAt,
  };
  return <InviteOffer first focus invite={invite} by={by} onLater={() => onLater(invite)} onDecline={() => onDecline(invite, by)} onProblem={setProblem} onJoined={setLanded} />;
}

/** 伺服器還沒更新，問不到是誰、哪一本，也不能拒絕。照以前的說法，仍然可以加入。 */
function LegacyInvite({ by, onClose, onProblem, onJoined }: { by: InviteKey; onClose: () => void; onProblem: (problem: JoinProblem) => void; onJoined: (ledger: JoinedLedger) => void }) {
  const { t } = useT();
  const tj = (key: string) => t(`ui.ledgers.join.${key}`);
  const { join, joined, busy, error } = useJoin({ onProblem, onJoined });
  return (
    <InviteFrame
      icon={Mail} title={tj('title')} error={error} first focus data-invite="legacy" data-move="invite-note"
      actions={(
        <>
          <Button type="button" variant="secondary" loading={busy && !joined} done={joined} onClick={() => join(by)}>{tj('accept')}</Button>
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{t('ui.settings.notNow')}</Button>
        </>
      )}
    >
      <p>{tj('body')}</p>
    </InviteFrame>
  );
}
