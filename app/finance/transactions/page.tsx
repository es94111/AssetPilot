import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import TransactionsClient from "@/components/features/transactions/TransactionsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function TransactionsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <TransactionsClient />
      </Suspense>
    </AppLayout>
  );
}
