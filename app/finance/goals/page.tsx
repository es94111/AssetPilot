import AppLayout from '@/components/layout/AppLayout';
import GoalsClient from '@/components/features/goals/GoalsClient';
import { requireServerAuth } from '@/lib/serverAuth';

export default async function GoalsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <GoalsClient />
    </AppLayout>
  );
}
