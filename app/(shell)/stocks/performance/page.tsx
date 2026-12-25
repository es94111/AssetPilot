import { Suspense } from "react";
import PerformanceClient from "@/components/features/stocks/PerformanceClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function PerformancePage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <PerformanceClient />
    </Suspense>
  );
}
