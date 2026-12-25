import { Suspense } from "react";
import LedgerManagementClient from "@/components/features/ledgers/LedgerManagementClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function LedgerSettingsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <LedgerManagementClient />
    </Suspense>
  );
}
