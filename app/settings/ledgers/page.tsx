import { Suspense } from "react";
import AppLayout from "@/components/layout/AppLayout";
import LedgerManagementClient from "@/components/features/ledgers/LedgerManagementClient";
import { PageSkeleton } from "@/components/ui/AsyncState";
import { requireServerAuth } from "@/lib/serverAuth";

type PageProps = {
  searchParams: Promise<{ invite?: string | string[] }>;
};

export default async function LedgerSettingsPage({ searchParams }: PageProps) {
  // 只用來決定登入後回到哪裡。邀請內容由瀏覽器端的元件自己從網址讀取。
  const params = await searchParams;
  const requestedInvite = Array.isArray(params.invite) ? params.invite[0] : params.invite;
  const inviteToken = requestedInvite && /^[a-f0-9]{64}$/i.test(requestedInvite)
    ? requestedInvite.toLowerCase()
    : "";
  const returnTo = inviteToken
    ? `/settings/ledgers?invite=${encodeURIComponent(inviteToken)}`
    : "/settings/ledgers";
  await requireServerAuth(returnTo);

  return (
    <AppLayout>
      <Suspense fallback={<PageSkeleton />}>
        <LedgerManagementClient />
      </Suspense>
    </AppLayout>
  );
}
