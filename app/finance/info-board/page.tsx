import AppLayout from '@/components/layout/AppLayout';
import InfoBoardClient from '@/components/features/info-board/InfoBoardClient';
import { requireServerAuth } from '@/lib/serverAuth';

export default async function InfoBoardPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <InfoBoardClient />
    </AppLayout>
  );
}
