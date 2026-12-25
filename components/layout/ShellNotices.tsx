'use client';

import { usePathname } from 'next/navigation';
import { Button } from '@/components/ui/button';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { ApiResponseError } from '@/lib/clientApi';
import { useCurrentUser } from './CurrentUserProvider';

/**
 * 身分或帳本清單讀取失敗時，說明哪些功能暫停並提供重試。頁面其他內容照常顯示。
 * 由頁首放在標題和分頁的下面：電腦和平板的標題疊在頂欄裡，提示放在標題前面會被蓋住。
 */
export default function ShellNotices() {
  const { error: userError, retry: retryUser } = useCurrentUser();
  const { error: ledgerError, retry: retryLedgers } = useActiveLedger();
  const pathname = usePathname();
  const { t } = useT();
  // 登入已經失效時，整頁會換成重新登入的說明。
  if ([userError, ledgerError].some(error => error instanceof ApiResponseError && error.status === 401)) return null;
  return (
    <>
      {!!userError && <Notice message={t('asyncState.identityFailed')} onRetry={retryUser} />}
      {/* 帳本管理頁自己會顯示清單的讀取失敗。 */}
      {!!ledgerError && pathname !== '/settings/ledgers' && <Notice message={t('asyncState.ledgersFailed')} onRetry={retryLedgers} />}
    </>
  );
}

function Notice({ message, onRetry }: { message: string; onRetry: () => void }) {
  const { t } = useT();
  return (
    <div role="alert" className="shell-alert">
      <span>{message}</span>
      <Button type="button" variant="outline" size="sm" onClick={onRetry}>{t('asyncState.retry')}</Button>
    </div>
  );
}
