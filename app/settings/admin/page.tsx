import AppLayout from "@/components/layout/AppLayout";
import AdminPageClient from "@/components/features/admin/AdminPageClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function AdminPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <AdminPageClient />
    </AppLayout>
  );
}
