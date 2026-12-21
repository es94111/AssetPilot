import AppLayout from '@/components/layout/AppLayout';
import { requireServerAuth } from '@/lib/serverAuth';
import MoreDirectory from './MoreDirectory';

export default async function MorePage() {
  const user = await requireServerAuth('/more');
  return <AppLayout user={user}><MoreDirectory userId={String(user?.id ?? '')} /></AppLayout>;
}
