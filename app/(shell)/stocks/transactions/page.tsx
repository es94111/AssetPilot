import { Suspense } from "react";
import StockTxClient from "@/components/features/stocks/StockTxClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function TransactionsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <StockTxClient />
    </Suspense>
  );
}
