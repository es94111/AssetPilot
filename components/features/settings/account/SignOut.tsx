'use client';

import { LogOut } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Notice } from '../../plan/parts';
import { useSignOut } from '../shared/useSignOut';

/** 登出這台裝置。 */
export function SignOut({ risky = false }: { /** 沒有任何登入方式，登出後就進不來。 */ risky?: boolean }) {
  const { t } = useT();
  const { leave, busy, error, dialog } = useSignOut();
  return (
    <div className="grid justify-items-start gap-2">
      {risky && <Notice className="w-full">{t('ui.settings.leave.signOutRisk')}</Notice>}
      <p className="type-body text-text2">{t('ui.settings.leave.signOutHint')}</p>
      <Button type="button" variant="outline" loading={busy} onClick={() => void leave(t('ui.settings.leave.signOut'))}><LogOut aria-hidden="true" strokeWidth={1.75} />{t('ui.settings.leave.signOut')}</Button>
      {error && <Notice role="alert" className="w-full">{t('ui.settings.leave.signOutFailed')}</Notice>}
      {dialog}
    </div>
  );
}
