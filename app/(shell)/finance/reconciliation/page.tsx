import { Suspense } from 'react';
import ReconciliationClient from '@/components/features/reconciliation/ReconciliationClient';
import { PageSkeleton } from '@/components/ui/AsyncState';

export default function ReconciliationPage() {
  return <Suspense fallback={<PageSkeleton />}><ReconciliationClient /></Suspense>;
}
