import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import DividendsClient from "@/components/features/stocks/DividendsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function DividendsPage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <DividendsClient />
      </Suspense>
    </AppLayout>
  );
}
