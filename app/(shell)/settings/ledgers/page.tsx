import type { Metadata } from "next";
import { Suspense } from "react";
import LedgerManagementClient from "@/components/features/ledgers/LedgerManagementClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

// 信裡的連結帶著權杖，不要跟著 Referer 留在代理伺服器的紀錄裡。
export const metadata: Metadata = { referrer: "strict-origin" };

export default function LedgerSettingsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}>
      <LedgerManagementClient />
    </Suspense>
  );
}
