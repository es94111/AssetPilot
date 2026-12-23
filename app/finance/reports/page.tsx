import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import ReportsClient from "@/components/features/reports/ReportsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function ReportsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <ReportsClient />
      </Suspense>
    </AppLayout>
  );
}
