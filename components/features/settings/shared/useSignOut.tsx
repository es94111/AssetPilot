'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { getQueueSummary } from '@/lib/clientOfflineQueue';
import { signOut } from '@/lib/signOut';
import { useAct } from './act';
import { ConfirmDialog, type Confirmation } from './Confirm';

/**
 * 登出這台裝置。伺服器確定登出以後才清掉這台裝置上的身分，失敗時留在原地。
 *
 * 還有沒送出去的帳時先問一次：那幾筆只存在這台裝置，換別人登入就會清掉，救不回來。
 */
export function useSignOut() {
  const { t } = useT();
  const { busy, error, run } = useAct();
  const [leaving, setLeaving] = useState(false);
  const [item, setItem] = useState<Confirmation | null>(null);

  /** action 是按鈕上的字。returnTo 只在換一個帳號繼續同一件事時給，見 lib/signOut.ts。 */
  const leave = async (action: string, returnTo = '') => {
    const { total: count } = getQueueSummary(), failed = t('ui.settings.leave.signOutFailed');
    if (count) {
      setItem({
        title: t('ui.settings.leave.unsentTitle', { count }), effects: [t('ui.settings.leave.unsentGone'), t('ui.settings.leave.unsentStay')],
        action, danger: true, run: () => signOut(returnTo), unsure: failed, onDone: () => setLeaving(true),
      });
    } else if (await run(() => signOut(returnTo), failed)) setLeaving(true);
  };
  // 換頁還要一下子，這段時間按鈕一直轉。
  return { leave, busy: busy || leaving, error, dialog: <ConfirmDialog item={item} onClose={() => setItem(null)} /> };
}
