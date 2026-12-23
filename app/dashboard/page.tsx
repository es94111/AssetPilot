import { Suspense } from 'react';
import AppLayout from '@/components/layout/AppLayout';
import { requireServerAuth } from '@/lib/serverAuth';
import DashboardClient, { DashboardSkeleton } from './DashboardClient';

export default async function DashboardPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<DashboardSkeleton />}>
        <DashboardClient />
      </Suspense>
    </AppLayout>
  );
}
