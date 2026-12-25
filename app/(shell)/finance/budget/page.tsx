import { Suspense } from "react";
import BudgetClient, { BudgetSkeleton } from "@/components/features/budget/BudgetClient";

export default function BudgetPage() {
  return (
    <Suspense fallback={<BudgetSkeleton />}>
      <BudgetClient />
    </Suspense>
  );
}
