import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import RealizedClient from "@/components/features/stocks/RealizedClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function RealizedPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <RealizedClient />
      </Suspense>
    </AppLayout>
  );
}
