'use client';

import { useSearchParams } from 'next/navigation';
import { useCallback, useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { PageSkeleton } from '@/components/ui/AsyncState';
import PageHeader from '@/components/layout/PageHeader';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { useReferenceLoad } from '@/hooks/useReferenceData';
import { useApiData } from '@/hooks/useApiData';
import { apiGet } from '@/lib/clientApi';
import { referenceKey } from '@/lib/referenceData';
import { useLedgerToday } from '../accounts/useLedgerToday';
import { Note } from '../data-transfer/Note';
import { changeUrl } from '../transactions/list/urlState';
import { History } from './History';
import { ImportForm } from './ImportForm';
import './reconcile.css';
import { Result } from './Result';
import type { AccountOption, Session } from './types';

const loadSessions = (): Promise<{ sessions: Session[] }> => apiGet('/api/reconciliation/sessions?limit=20');

export default function ReconciliationClient() {
  const { activeId, error } = useActiveLedger();
  // 還不知道是哪一本時先等一下。帳本晚一點才讀到的話整頁會重來，剛選好的檔案就不見了。
  if (!activeId && !error) return <PageSkeleton />;
  return <Reconciliation key={activeId} ledgerId={activeId} />;
}

function Reconciliation({ ledgerId }: { ledgerId: string }) {
  const { t } = useT();
  const { canWrite, readOnly, timezone } = useActiveLedger();
  const params = useSearchParams();
  const openId = params.get('session');
  // 帳戶頁會帶著 accountId 連過來。看完結果回到這裡時還要留著。
  const [firstAccount] = useState(() => params.get('accountId') ?? '');
  const sessions = useApiData(loadSessions);
  const key = referenceKey(useCurrentUser().user?.id, ledgerId);
  const { reference, failed: referenceFailed, retry: loadAccounts } = useReferenceLoad(key);
  const today = useLedgerToday(timezone, () => {});
  const accounts = (reference?.accounts ?? null) as AccountOption[] | null;

  const open = useCallback((id: string) => changeUrl((search) => { search.set('session', id); search.delete('accountId'); }, {}, true), []);
  const back = useCallback(() => { sessions.reload(); changeUrl((search) => search.delete('session'), {}, true); }, [sessions]);
  // 換到結果或回到清單時從頭看起，報讀軟體也知道換了畫面。
  const top = useRef<HTMLDivElement>(null);
  const before = useRef(openId);
  useEffect(() => {
    if (before.current === openId) return;
    before.current = openId;
    window.scrollTo({ top: 0 });
    top.current?.focus({ preventScroll: true });
  }, [openId]);

  return (
    <div className="rec-page">
      <PageHeader title={t('ui.tx.title')} />
      <div ref={top} tabIndex={-1} className="outline-none">
        {openId ? (
          <Result key={openId} id={openId} ledgerId={ledgerId} canWrite={canWrite} today={today} accounts={accounts} accountsFailed={referenceFailed && !accounts} onRetryAccounts={loadAccounts} categories={reference?.categories ?? []} onBack={back} />
        ) : (
          <div className="grid grid-cols-1 gap-6">
            {canWrite && <ImportForm ledgerId={ledgerId} today={today} accounts={accounts} accountsFailed={referenceFailed && !accounts} onRetryAccounts={loadAccounts} firstAccount={firstAccount} onDone={(id) => { sessions.reload(); open(id); }} onUnsure={sessions.reload} />}
            {readOnly && <Note title={t('ui.reconcile.viewer.title')}>{t('ui.reconcile.viewer.hint')}</Note>}
            <History ledgerId={ledgerId} today={today} timezone={timezone} state={sessions} canWrite={canWrite} onOpen={open} />
          </div>
        )}
      </div>
    </div>
  );
}
