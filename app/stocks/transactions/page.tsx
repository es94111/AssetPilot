import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import StockTxClient from "@/components/features/stocks/StockTxClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function TransactionsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <StockTxClient />
      </Suspense>
    </AppLayout>
  );
}
