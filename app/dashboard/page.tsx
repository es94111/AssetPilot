import { Suspense } from 'react';
import AppLayout from '@/components/layout/AppLayout';
import DashboardClient, { DashboardSkeleton } from './DashboardClient';

export default function DashboardPage() {
  return (
    <AppLayout>
      <Suspense fallback={<DashboardSkeleton />}>
        <DashboardClient />
      </Suspense>
    </AppLayout>
  );
}
