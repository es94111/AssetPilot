import { Suspense } from "react";
import AccountsClient from "@/components/features/accounts/AccountsClient";
import { PageSkeleton } from "@/components/ui/AsyncState";

export default function AccountsPage() {
  return (
    <Suspense fallback={<PageSkeleton />}><AccountsClient /></Suspense>
  );
}
