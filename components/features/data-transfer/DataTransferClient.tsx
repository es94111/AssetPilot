'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Card } from '@/components/ui/Card';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useSessionRole } from '@/hooks/useSessionRole';
import { getActiveLedgerId } from '@/lib/clientApi';
import { DatabasePanel } from './backup/DatabasePanel';
import { MegaPanel } from './backup/MegaPanel';
import { ResticPanel } from './backup/ResticPanel';
import { BundlePanel } from './BundlePanel';
import { ExportPanel } from './ExportPanel';
import { ImportPanel } from './importing/ImportPanel';
import { Note } from './Note';
import './transfer.css';

/** 依「我想做什麼」分段：放資料進來、拿去試算表、換伺服器，管理員另外有整站與雲端備份。 */
export default function DataTransferClient() {
  const { t } = useT();
  const { activeId, readOnly, error: ledgerError } = useActiveLedger();
  // 還不知道是哪一本時先不顯示匯入。帳本晚一點才讀到的話整塊會重來，剛選好的檔案就不見了。
  const waiting = !activeId && !ledgerError;
  const { data: user, error: roleError, reload: reloadRole } = useSessionRole();
  return (
    <div className="tr-page">
      <PageHeader title={t('ui.shell.nav.settings')} />
      <div className="tr-cards grid grid-cols-1 gap-5">
        {readOnly ? <Note title={t('ui.transfer.viewer.title')}>{t('ui.transfer.viewer.hint')}</Note> : waiting ? <Card><Loading className="grid grid-cols-1 gap-3"><Skeleton className="h-6 w-56" /><Skeleton className="h-[15.625rem] w-full tablet:h-[13.125rem]" /></Loading></Card> : <ImportPanel key={`import-${activeId}`} ledgerId={activeId} />}
        <ExportPanel ledgerId={activeId || getActiveLedgerId()} />
        <BundlePanel />
        {/* 個人的匯入匯出不受影響，只有管理員區塊要等權限確認。 */}
        {!!roleError && <LoadErrorState error={roleError} onRetry={reloadRole} />}
        {user?.isAdmin && <h2 className="type-section pt-3 -mb-2">{t('ui.transfer.adminTitle')}</h2>}
        {user?.isSuperAdmin && <DatabasePanel />}
        {user?.isSuperAdmin && <ResticPanel />}
        {user?.isAdmin && <MegaPanel canChange={user.isSuperAdmin} />}
      </div>
    </div>
  );
}
