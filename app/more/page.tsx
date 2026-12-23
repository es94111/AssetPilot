import AppLayout from '@/components/layout/AppLayout';
import { requireServerAuth } from '@/lib/serverAuth';
import MoreDirectory from './MoreDirectory';

export default async function MorePage() {
  await requireServerAuth('/more');
  return <AppLayout><MoreDirectory /></AppLayout>;
}
