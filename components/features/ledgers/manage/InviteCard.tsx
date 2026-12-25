'use client';

import Link from 'next/link';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { useHomeData } from '../../home/useHomeData';
import { StepUpError } from '../../settings/Reauth';
import { send, useAct } from '../../settings/shared/act';

type Problem = 'gone' | 'wrong' | 'already';

/** 從邀請信點進來。加入以前先說會看到什麼，不能用時說原因和下一步。 */
export function InviteCard({ token, broken, onJoined, onClose, onUnsure }: {
  token: string; broken: boolean; onJoined: (ledgerId: string) => void; onClose: () => void; onUnsure: () => void;
}) {
  const { t } = useT();
  const tj = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.join.${key}`, vars);
  const toast = useToast();
  const { busy, error, run } = useAct(onUnsure);
  const [problem, setProblem] = useState<Problem | null>(broken ? 'gone' : null);
  const email = useHomeData<{ user?: { email?: string } }>(problem === 'wrong' ? '/api/auth/me' : null).data?.user?.email ?? '';
  const accept = async () => {
    let ledgerId = '';
    const done = await run(async () => {
      try {
        ({ ledgerId } = await send('POST', '/api/ledgers/invitations/accept', { token }));
      } catch (reason) {
        const status = reason instanceof ApiResponseError ? reason.status : 0;
        const known = ({ 403: 'wrong', 404: 'gone', 409: 'already' } as Record<number, Problem>)[status];
        if (!known) throw reason;
        setProblem(known);
      }
    }, tj('unsure'));
    if (!done || !ledgerId) return;
    toast(tj('joined'), 'success');
    onJoined(String(ledgerId));
  };
  return (
    <Card className="desktop:p-6" aria-labelledby="invite-title" data-invite={problem ?? 'open'}>
      <div role="status">
        <h2 id="invite-title" className="type-title text-pretty">{tj(problem ? `${problem}Title` : 'title')}</h2>
        <p className="type-body mt-1 max-w-[40rem] text-pretty text-text2 [overflow-wrap:anywhere]">{tj(problem ?? 'body', { email })}</p>
      </div>
      <div className="mt-4 grid gap-3">
        <StepUpError flush error={error} />
        <div className="flex flex-wrap gap-2">
          {!problem && <Button type="button" variant="secondary" loading={busy} onClick={accept}>{tj('accept')}</Button>}
          {problem === 'wrong' && <Link href="/settings/account" className={buttonVariants({ variant: 'secondary' })}>{tj('account')}</Link>}
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{problem ? tj('close') : t('ui.settings.notNow')}</Button>
        </div>
      </div>
    </Card>
  );
}
