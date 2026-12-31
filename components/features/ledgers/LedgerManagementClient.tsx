'use client';

import { Plus } from 'lucide-react';
import { useRouter, useSearchParams } from 'next/navigation';
import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { ListMotion } from '@/components/ui/ListMotion';
import { Row } from '@/components/ui/Row';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { setActiveLedgerId } from '@/lib/clientApi';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import '../plan/plan.css';
import { Columns, Group } from '../settings/shared/list';
import { useWhen } from '../settings/shared/when';
import { useInviteCards } from './invites/useInviteCards';
import { LedgerDetail } from './manage/LedgerDetail';
import { inviteToken, type Ledger } from './manage/model';
import { CreateSheet } from './manage/sheets';
import { useActiveLedger } from './LedgerSwitcher';

const LIST = 'ledger-list';

/** 帳本與成員：左邊選一本，右邊看有誰、能做什麼。只是看，不會換掉現在記帳用的那一本。 */
export default function LedgerManagementClient() {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, number>) => t(`ui.ledgers.${key}`, vars);
  const router = useRouter();
  const params = useSearchParams();
  const feed = useHomeData<Ledger[]>('/api/ledgers');
  const { activeId, retry } = useActiveLedger();
  const { timezone } = useWhen();
  // 從首頁的「誰加入了」過來時，直接看那一本。
  const [viewing, setViewing] = useState(params.get('ledger') ?? '');
  const [creating, setCreating] = useState(0);
  const detail = useRef<HTMLDivElement>(null);
  const ledgers = Array.isArray(feed.data) ? feed.data : null;
  const shown = ledgers?.find((ledger) => ledger.id === viewing) ?? ledgers?.find((ledger) => ledger.id === activeId) ?? ledgers?.find((ledger) => ledger.isPersonal) ?? ledgers?.[0];

  const view = (id: string) => {
    setViewing(id);
    // 手機上內容在清單下面，選了要看得到。
    if (window.matchMedia('(max-width: 74.99em)').matches) requestAnimationFrame(() => detail.current?.scrollIntoView({ block: 'start', behavior: 'smooth' }));
  };
  /** 建立之後，接下來就用這一本記帳。 */
  const adopt = (id: string) => { setActiveLedgerId(id); setViewing(id); feed.reload(); };
  const left = () => {
    const personal = ledgers?.find((ledger) => ledger.isPersonal);
    // 換掉目前的帳本時，切換清單會自己重讀。
    if (personal && shown?.id === activeId) setActiveLedgerId(personal.id);
    else retry();
    setViewing('');
    feed.reload();
  };
  const invites = useInviteCards({
    ...inviteToken(params.get('invite') ?? ''), asked: params.get('invited') === '1', late: ledgers !== null, listId: LIST,
    onClose: () => router.replace('/settings/ledgers', { scroll: false }),
  });

  return (
    <>
      <PageHeader title={t('ui.shell.nav.settings')} />
      <div data-settings="ledgers"><ListMotion version={invites.version} scope="ledgers" className="plan-stack">
        {invites.cards}
        {ledgers && shown ? (
          <>
            {feed.error ? <Stale error={feed.error} at={feed.at} timezone={timezone} onRetry={feed.reload} /> : null}
            <Columns wide="end" data-move="ledgers">
              <div className="plan-stack">
                <Group
                  id={LIST} title={tl('list')} hint={ledgers.length > 1 ? tl('listHint') : undefined}
                  foot={<Button type="button" variant="outline" className="justify-self-start" onClick={() => setCreating(Date.now())}><Plus aria-hidden="true" strokeWidth={1.75} />{tl('create')}</Button>}
                >
                  {ledgers.map((ledger) => (
                    <li key={ledger.id} data-ledger={ledger.id}>
                      <Row
                        title={ledger.isShared ? ledger.name : t('ledger.personal')} selected={ledger.id === shown.id} onClick={() => view(ledger.id)}
                        detail={ledger.isShared ? `${tl('people', { count: ledger.memberCount })}・${tl(`role.${ledger.role}`)}` : tl('onlyYou')}
                        amount={ledger.id === activeId ? <span className="type-sub font-semibold text-accent-text">{tl('active')}</span> : undefined}
                      />
                    </li>
                  ))}
                </Group>
              </div>
              <div ref={detail} className="plan-stack scroll-mt-20"><LedgerDetail key={shown.id} ledger={shown} onChange={feed.reload} onLeft={left} /></div>
            </Columns>
          </>
        ) : feed.error ? <LoadErrorState error={feed.error} onRetry={feed.reload} /> : (
          <Loading className="plan-stack"><Skeleton className="h-40 w-full rounded-card" /><Skeleton className="h-64 w-full rounded-card" /></Loading>
        )}
      </ListMotion></div>
      <CreateSheet key={creating} open={creating > 0} onClose={() => setCreating(0)} onCreated={adopt} onUnsure={feed.reload} />
    </>
  );
}
