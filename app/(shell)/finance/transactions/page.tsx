import { Suspense } from "react";
import TransactionsClient from "@/components/features/transactions/TransactionsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function TransactionsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <TransactionsClient />
    </Suspense>
  );
}
