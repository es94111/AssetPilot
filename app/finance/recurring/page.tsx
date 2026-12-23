import AppLayout from "@/components/layout/AppLayout";
import RecurringClient from "@/components/features/recurring/RecurringClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function RecurringPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <RecurringClient />
    </AppLayout>
  );
}
