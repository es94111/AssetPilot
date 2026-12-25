'use client';

import { Suspense } from 'react';
import AdminClient from '@/components/features/admin/AdminClient';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { ForbiddenState, LoadErrorState, PageSkeleton } from '@/components/ui/AsyncState';
import { useSessionRole } from '@/hooks/useSessionRole';

/** 確認管理員身分後才載入後台，一般使用者看到沒有權限的說明，也不會送出任何後台的請求。 */
export default function AdminPageClient() {
  const { t } = useT();
  const { data: role, error, reload } = useSessionRole();
  const content = () => {
    if (error) return <LoadErrorState error={error} onRetry={reload} />;
    if (!role) return <PageSkeleton />;
    if (!role.isAdmin) return <ForbiddenState />;
    return <Suspense fallback={<PageSkeleton />}><AdminClient canWrite={role.isSuperAdmin} onRoleChanged={reload} /></Suspense>;
  };
  return (
    <div>
      <PageHeader title={t('ui.shell.tabs.admin')} />
      {content()}
    </div>
  );
}
