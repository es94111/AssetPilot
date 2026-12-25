import { Suspense } from "react";
import RealizedClient from "@/components/features/stocks/RealizedClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function RealizedPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <RealizedClient />
    </Suspense>
  );
}
