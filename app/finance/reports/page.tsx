import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import ReportsClient from "@/components/features/reports/ReportsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function ReportsPage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <ReportsClient />
      </Suspense>
    </AppLayout>
  );
}
