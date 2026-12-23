import AppLayout from '@/components/layout/AppLayout';
import CalendarClient from '@/components/features/calendar/CalendarClient';
import { requireServerAuth } from '@/lib/serverAuth';

export default async function CalendarPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <CalendarClient />
    </AppLayout>
  );
}
