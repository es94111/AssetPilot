'use client';

import { BookOpen } from 'lucide-react';
import Link from 'next/link';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card, type CardProps } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';

/** 整本帳還沒有紀錄。首頁的個人帳本改用 StartCard 帶著記第一筆，這裡只有共用帳本和交易頁會用到。 */
export function Welcome(props: CardProps) {
  const { t } = useT();
  const { quickAdd, setPanel } = useShell();
  const { readOnly, ledgers, activeId } = useActiveLedger();
  const shared = ledgers.some(({ id, isPersonal }) => id === activeId && !isPersonal);
  const [title, hint] = readOnly ? ['viewer', 'viewerHint'] : shared ? ['shared', 'sharedHint'] : ['title', 'hint'];
  return (
    <Card {...props}>
      <EmptyState
        character="pilot" title={t(`ui.home.welcome.${title}`)} hint={t(`ui.home.welcome.${hint}`)}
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
