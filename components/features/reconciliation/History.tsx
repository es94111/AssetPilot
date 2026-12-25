'use client';

import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import type { useApiData } from '@/hooks/useApiData';
import { partsInTz } from '@/lib/userTime';
import { rangeText, shortDate } from '../transactions/list/filters';
import { differences, type Session } from './types';
import { isFinished } from './useMarks';

/** 歷次對帳，最近 20 次。每一次都可以重新打開，接著上次處理到的地方。 */
export function History({ ledgerId, today, timezone, state, canWrite, onOpen }: {
  ledgerId: string; today: string; timezone: string; canWrite: boolean; onOpen: (id: string) => void;
  state: ReturnType<typeof useApiData<{ sessions: Session[] }>>;
}) {
  const { t } = useT();
  const sessions = state.data?.sessions;
  const [finished, setFinished] = useState<ReadonlySet<string>>(new Set());
  useEffect(() => { setFinished(new Set((sessions ?? []).filter(({ id }) => isFinished(ledgerId, id)).map(({ id }) => id))); }, [sessions, ledgerId]);
  const when = (ms: number) => {
    const at = partsInTz(timezone || 'Asia/Taipei', Number(ms));
    const two = (value: number) => String(value).padStart(2, '0');
    const date = `${at.year}-${two(at.month)}-${two(at.day)}`;
    return `${shortDate(date, today || date)} ${two(at.hour)}:${two(at.minute)}`;
  };
  return (
    <section aria-labelledby="reconcile-history">
      <h2 id="reconcile-history" className="type-section pb-3">{t('ui.reconcile.history.title')}</h2>
      {state.error ? <Card><ErrorState error={state.error} onRetry={() => void state.reload()} /></Card> : (
        <Card padded={false}>
          {!sessions && <SkeletonRows count={3} />}
          {sessions?.length === 0 && <EmptyState compact title={t('ui.reconcile.history.empty')} hint={canWrite ? t('ui.reconcile.history.emptyHint') : undefined} />}
          {!!sessions?.length && (
            <ul>
              {sessions.map((session) => {
                const count = differences(session);
                return (
                  <li key={session.id}>
                    <Row
                      title={session.filename || t('ui.reconcile.history.noName')} onClick={() => onOpen(session.id)}
                      detail={<>{t('ui.reconcile.history.when', { time: when(session.createdAt) })}{session.periodStart && <> · {t('ui.reconcile.history.period', { range: rangeText(session.periodStart, session.periodEnd, today || session.periodEnd) })}</>}</>}
                      amount={<span className={finished.has(session.id) || !count ? 'type-body font-medium text-text2' : 'type-body font-semibold'}>{finished.has(session.id) ? t('ui.reconcile.history.done') : count ? t('ui.reconcile.history.count', { count }) : t('ui.reconcile.history.same')}</span>}
                    />
                  </li>
                );
              })}
            </ul>
          )}
        </Card>
      )}
    </section>
  );
}
