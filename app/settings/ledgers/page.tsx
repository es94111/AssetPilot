import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import LedgerManagementClient from "@/components/features/ledgers/LedgerManagementClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function LedgerSettingsPage() {
  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <LedgerManagementClient />
      </Suspense>
    </AppLayout>
  );
}
