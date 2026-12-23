import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import PerformanceClient from "@/components/features/stocks/PerformanceClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function PerformancePage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <PerformanceClient />
      </Suspense>
    </AppLayout>
  );
}
