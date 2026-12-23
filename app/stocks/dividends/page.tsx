import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import DividendsClient from "@/components/features/stocks/DividendsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function DividendsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <DividendsClient />
      </Suspense>
    </AppLayout>
  );
}
