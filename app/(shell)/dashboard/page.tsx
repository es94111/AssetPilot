import { Suspense } from 'react';
import HomeClient, { HomeSkeleton } from '@/components/features/home/HomeClient';

export default function DashboardPage() {
  return (
    <Suspense fallback={<HomeSkeleton />}>
      <HomeClient />
    </Suspense>
  );
}
