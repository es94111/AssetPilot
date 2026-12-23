export const dynamic = 'force-dynamic';
import AppLayout from '../../../components/layout/AppLayout';
import DataTransferClient from '../../../components/features/data-transfer/DataTransferClient';
import { requireServerAuth } from '../../../lib/serverAuth';

export default async function DataTransferPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <DataTransferClient />
    </AppLayout>
  );
}
