import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import StockTxClient from "@/components/features/stocks/StockTxClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function TransactionsPage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <StockTxClient />
      </Suspense>
    </AppLayout>
  );
}
