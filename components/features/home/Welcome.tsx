'use client';

import { BookOpen } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { InlineGuide } from '@/components/features/guide/LazyGuide';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card, type CardProps } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';

const dismissed = new Set<string>();

/** 只在個人空帳本首頁展開教學，不擋住交易頁或直達表單。 */
export function Welcome({ offerGuide = false, ...props }: CardProps & { offerGuide?: boolean }) {
  const { t } = useT();
  const { quickAdd, setPanel } = useShell();
  const { readOnly, canWrite, ledgers, activeId } = useActiveLedger();
  const { user } = useCurrentUser();
  const key = 'assetpilot:guide:welcome:' + user?.id;
  const [failed, setFailed] = useState(false);
  const [closed, setClosed] = useState(() => {
    if (dismissed.has(key)) return true;
    try { return localStorage.getItem(key) === '1'; } catch { return false; }
  });

  if (offerGuide && user && !closed && !failed && canWrite && ledgers.some(item => item.id === activeId && item.isPersonal)) {
    const close = () => {
      dismissed.add(key);
      try { localStorage.setItem(key, '1'); } catch { /* 無法儲存時，這次開啟期間仍可跳過。 */ }
      setClosed(true);
    };
    return (
      <Card padded={false} {...props}>
        <InlineGuide first onFail={() => setFailed(true)} onClose={close} onAdd={() => { close(); quickAdd(); }} />
      </Card>
    );
  }
  return (
    <Card {...props}>
      <EmptyState
        character="pilot" title={t(readOnly ? 'ui.home.welcome.viewer' : 'ui.home.welcome.title')}
        hint={readOnly ? undefined : t('ui.home.welcome.hint')}
        action={<>
          {!readOnly && <>
            <Button type="button" onClick={() => quickAdd()}>{t('ui.shell.add')}</Button>
            <Link href="/settings/export" className={buttonVariants({ variant: 'outline' })}>{t('ui.home.welcome.import')}</Link>
          </>}
          <Button type="button" variant="ghost" onClick={() => setPanel('guide')}><BookOpen aria-hidden />{t('ui.guide.title')}</Button>
        </>}
      />
    </Card>
  );
}
