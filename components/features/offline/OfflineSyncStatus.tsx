'use client';

// 掛在外框（AppLayout）：
//   1. 恢復連線時，自動送出離線記的帳。
//   2. 說明現在沒有網路、還有幾筆沒送出。
//   3. 伺服器拒絕的（例如帳戶已經刪掉）不會自己好，要人來決定，在 UnsentSheet 處理。

import { useEffect, useState } from 'react';
import { CloudOff, CloudUpload, TriangleAlert } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button } from '@/components/ui/button';
import { setOfflineQueueUser, startOfflineSync } from '@/lib/clientOfflineQueue';
import type { QueueSummary } from '@/lib/offlineQueueCore';

function isBrowserOffline(): boolean {
  return typeof navigator !== 'undefined' && navigator.onLine === false;
}

/** `userId` 在伺服器確認登入者之前是 null，這段期間只顯示離線提示，不綁定也不送出佇列。 */
export default function OfflineSyncStatus({ userId }: { userId: string | null }) {
  const { t } = useT();
  const { setPanel } = useShell();
  const [summary, setSummary] = useState<QueueSummary>({ pending: 0, failed: 0, total: 0 });
  const [offline, setOffline] = useState(isBrowserOffline);

  useEffect(() => {
    if (!userId) return;
    // 身分切換／清理必須先於自動同步，否則子元件的 effect 可能在 AppLayout
    // 綁定 userId 前先以舊／未綁定的 key 讀取並送出佇列。
    setOfflineQueueUser(userId);
    return startOfflineSync(setSummary);
  }, [userId]);

  useEffect(() => {
    const goOnline = () => setOffline(false);
    const goOffline = () => setOffline(true);
    window.addEventListener('online', goOnline);
    window.addEventListener('offline', goOffline);
    setOffline(isBrowserOffline());
    return () => {
      window.removeEventListener('online', goOnline);
      window.removeEventListener('offline', goOffline);
    };
  }, []);

  const { pending, failed } = summary;
  if (!offline && pending === 0 && failed === 0) return null;
  const Icon = offline ? CloudOff : CloudUpload;
  return (
    <div role="status">
      {(offline || pending > 0) && (
        <div className="shell-float offline-sync-bar">
          <Icon size={20} strokeWidth={1.75} aria-hidden="true" />
          <p>{t(offline ? (pending ? 'ui.shell.unsent.offlineWith' : 'ui.shell.unsent.offline') : 'ui.shell.unsent.sending', { count: pending })}</p>
        </div>
      )}
      {failed > 0 && (
        <div className="shell-float">
          <TriangleAlert size={20} strokeWidth={1.75} aria-hidden="true" />
          <p>{t('ui.shell.unsent.failed', { count: failed })}</p>
          <div className="shell-float-actions"><Button type="button" variant="outline" onClick={() => setPanel('unsent')}>{t('ui.shell.unsent.open')}</Button></div>
        </div>
      )}
    </div>
  );
}
