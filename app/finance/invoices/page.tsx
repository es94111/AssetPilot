import AppLayout from '@/components/layout/AppLayout';
import InvoicesClient from '@/components/features/invoices/InvoicesClient';
import { requireServerAuth } from '@/lib/serverAuth';

export const dynamic = 'force-dynamic';

export default async function InvoicesPage() {
  const user = await requireServerAuth();
  return <AppLayout user={user}><InvoicesClient /></AppLayout>;
}
