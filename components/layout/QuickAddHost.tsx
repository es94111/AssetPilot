'use client';

import { useSearchParams } from 'next/navigation';
import { useEffect } from 'react';
import TransactionForm from '@/components/features/transactions/form/LazyTransactionForm';
import { usePreparedFormData } from '@/components/features/transactions/form/useFormData';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useCurrentUser } from './CurrentUserProvider';
import { useShell } from './ShellContext';

/**
 * 記一筆掛在外框上，任何頁面都能直接打開，不必先換到交易頁。
 * 網址帶 ?action=add（手機桌面捷徑、書籤、行事曆）也由這裡打開，可以再帶 date=YYYY-MM-DD。
 */
export default function QuickAddHost() {
  const { adding, quickAdd, closeQuickAdd } = useShell();
  const { user } = useCurrentUser();
  const { activeId, canWrite, readOnly } = useActiveLedger();
  usePreparedFormData(canWrite && user ? user.id : null, activeId);
  const params = useSearchParams();
  const requested = params.get('action') === 'add';
  const date = params.get('date') ?? undefined;

  useEffect(() => {
    // 帳本還沒讀到以前，不知道能不能記。
    if (!requested || (!canWrite && !readOnly)) return;
    // 先把參數拿掉，重新整理或按上一頁才不會又打開。頁碼與篩選都留著。
    const url = new URL(window.location.href);
    url.searchParams.delete('action');
    url.searchParams.delete('date');
    window.history.replaceState(window.history.state, '', url);
    if (canWrite) quickAdd({ date });
  }, [requested, canWrite, readOnly, date, quickAdd]);

  return <TransactionForm open={adding !== null} mode="create" initial={adding ?? undefined} onClose={closeQuickAdd} />;
}
