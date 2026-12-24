import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import PerformanceClient from "@/components/features/stocks/PerformanceClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function PerformancePage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <PerformanceClient />
      </Suspense>
    </AppLayout>
  );
}
