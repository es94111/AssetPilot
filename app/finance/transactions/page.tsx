import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import TransactionsClient from "@/components/features/transactions/TransactionsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function TransactionsPage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <TransactionsClient />
      </Suspense>
    </AppLayout>
  );
}
