import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import LedgerManagementClient from "@/components/features/ledgers/LedgerManagementClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireLedgerSettingsAuth } from "@/lib/serverAuth";

type PageProps = {
  searchParams: Promise<{ invite?: string | string[] }>;
};

export default async function LedgerSettingsPage({ searchParams }: PageProps) {
  await requireLedgerSettingsAuth(searchParams);

  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <LedgerManagementClient />
      </Suspense>
    </AppLayout>
  );
}
