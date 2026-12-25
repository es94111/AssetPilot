import { Suspense } from "react";
import DividendsClient from "@/components/features/stocks/DividendsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function DividendsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <DividendsClient />
    </Suspense>
  );
}
