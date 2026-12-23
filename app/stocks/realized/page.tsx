import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import RealizedClient from "@/components/features/stocks/RealizedClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function RealizedPage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <RealizedClient />
      </Suspense>
    </AppLayout>
  );
}
