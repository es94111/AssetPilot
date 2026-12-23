import AppLayout from "@/components/layout/AppLayout";
import McpConnectionsClient from "@/components/features/settings/McpConnectionsClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function McpConnectionsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <McpConnectionsClient />
    </AppLayout>
  );
}
