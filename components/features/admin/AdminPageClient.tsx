'use client';

import AdminClient from '@/components/features/admin/AdminClient';
import { ForbiddenState, LoadErrorState, PageSkeleton } from '@/components/ui/AsyncState';
import { useSessionRole } from '@/hooks/useSessionRole';

/** 確認管理員身分後才載入後台，一般使用者看到沒有權限的說明。 */
export default function AdminPageClient() {
  const { data: role, error, reload } = useSessionRole();
  if (error) return <LoadErrorState error={error} onRetry={reload} />;
  if (!role) return <PageSkeleton />;
  return role.isAdmin ? <AdminClient isSuperAdmin={role.isSuperAdmin} /> : <ForbiddenState />;
}
