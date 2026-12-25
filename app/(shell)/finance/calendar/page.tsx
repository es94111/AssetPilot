import { Suspense } from 'react';
import CalendarClient from '@/components/features/calendar/CalendarClient';
import { PageSkeleton } from '@/components/ui/AsyncState';

export default function CalendarPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <CalendarClient />
    </Suspense>
  );
}
