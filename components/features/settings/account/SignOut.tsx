'use client';

import { LogOut } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { pauseLoginRedirect } from '@/lib/clientApi';
import { notifyOfflineQueueLogout } from '@/lib/clientOfflineQueue';
import { Notice } from '../../plan/parts';

/** 登出這台裝置。伺服器確定登出以後才清掉這台裝置上的身分，失敗時留在原地。 */
export function SignOut({ risky = false }: { /** 沒有任何登入方式，登出後就進不來。 */ risky?: boolean }) {
  const { t } = useT();
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const signOut = async () => {
    setBusy(true);
    setFailed(false);
    pauseLoginRedirect(true);
    try {
      const response = await fetch('/api/auth/logout', { method: 'POST' });
      if (!response.ok) throw new Error();
      notifyOfflineQueueLogout();
      window.location.assign('/login');
    } catch {
      pauseLoginRedirect(false);
      setFailed(true);
      setBusy(false);
    }
  };
  return (
    <div className="grid justify-items-start gap-2">
      {risky && <Notice className="w-full">{t('ui.settings.leave.signOutRisk')}</Notice>}
      <p className="type-body text-text2">{t('ui.settings.leave.signOutHint')}</p>
      <Button type="button" variant="outline" loading={busy} onClick={signOut}><LogOut aria-hidden="true" strokeWidth={1.75} />{t('ui.settings.leave.signOut')}</Button>
      {failed && <Notice role="alert" className="w-full">{t('ui.settings.leave.signOutFailed')}</Notice>}
    </div>
  );
}
