import AppLayout from "@/components/layout/AppLayout";
import AccountsClient from "@/components/features/accounts/AccountsClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function AccountsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <AccountsClient />
    </AppLayout>
  );
}
