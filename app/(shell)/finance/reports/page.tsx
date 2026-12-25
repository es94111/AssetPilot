import { Suspense } from "react";
import ReportsClient from "@/components/features/reports/ReportsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function ReportsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <ReportsClient />
    </Suspense>
  );
}
