import AppLayout from "@/components/layout/AppLayout";
import BudgetClient from "@/components/features/budget/BudgetClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function BudgetPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <BudgetClient />
    </AppLayout>
  );
}
