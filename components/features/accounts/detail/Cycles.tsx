'use client';

import { useState } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useHomeData } from '../../home/useHomeData';
import { shortDate, type Account } from '../model';
import { useWords } from '../words';
import { Section } from './Section';

interface CycleList { currency: string; cycles: { start: string; end: string; current: boolean; spending: number; payment: number }[] }
const FEW = 4;

/** 每一期刷了多少、還了多少。還款算回它清償的那一期。 */
export function Cycles({ account, today }: { account: Account; today: string }) {
  const { t } = useWords();
  const [more, setMore] = useState(false);
  const list = useHomeData<CycleList>(`/api/accounts/${encodeURIComponent(account.id)}/cycles?count=12`);
  const cycles = list.data?.cycles ?? [];
  return (
    <Section title={t('ui.accounts.cycles.title')}>
      {!list.data ? (list.error ? <ErrorState className="px-0 py-4" error={list.error} onRetry={list.reload} /> : <Loading><Skeleton className="h-40 w-full" /></Loading>) : (
        <>
          <table className="acct-cycles">
            <caption className="sr-only">{t('ui.accounts.cycles.title')}</caption>
            <thead><tr><th scope="col">{t('features.accounts.cycles.period')}</th><th scope="col">{t('ui.accounts.cycles.spent')}</th><th scope="col">{t('ui.accounts.cycles.paid')}</th></tr></thead>
            <tbody>
              {(more ? cycles : cycles.slice(0, FEW)).map((cycle) => (
                <tr key={cycle.start}>
                  <th scope="row">{shortDate(cycle.start)}–{cycle.end < `${today.slice(0, 4)}-01-01` ? shortDate(cycle.end, today) : shortDate(cycle.end)}{cycle.current && <span className="type-sub block text-text2">{t('ui.accounts.cycles.current')}</span>}</th>
                  <td><Money value={cycle.spending} currency={list.data!.currency} /></td>
                  <td>{cycle.current ? <span className="type-sub text-text2">{t('ui.accounts.cycles.notYet')}</span> : <Money value={cycle.payment} currency={list.data!.currency} />}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="type-sub mt-2 text-text2">{t('ui.accounts.cycles.help')}</p>
          {cycles.length > FEW && <Button type="button" variant="ghost" className="-ms-4 mt-1 text-accent-text" aria-expanded={more} onClick={() => setMore(!more)}>{t(more ? 'ui.accounts.cycles.less' : 'ui.accounts.cycles.more', { count: cycles.length })}</Button>}
        </>
      )}
    </Section>
  );
}
