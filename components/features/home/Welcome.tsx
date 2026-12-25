'use client';

import Link from 'next/link';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card, type CardProps } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';

/** 整本帳還沒有紀錄：一句話和兩個開始的方法。首頁與交易頁共用。檢視者不能記帳，只說明目前沒有資料。 */
export function Welcome(props: CardProps) {
  const { t } = useT();
  const { quickAdd } = useShell();
  const { readOnly } = useActiveLedger();
  if (readOnly) return <Card {...props}><EmptyState title={t('ui.home.welcome.viewer')} character="pilot" /></Card>;
  return (
    <Card {...props}>
      <EmptyState
        character="pilot" title={t('ui.home.welcome.title')} hint={t('ui.home.welcome.hint')}
        action={<><Button type="button" onClick={() => quickAdd()}>{t('ui.shell.add')}</Button><Link href="/settings/export" className={buttonVariants({ variant: 'outline' })}>{t('ui.home.welcome.import')}</Link></>}
      />
    </Card>
  );
}
