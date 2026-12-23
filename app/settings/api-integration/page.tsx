import AppLayout from "@/components/layout/AppLayout";
import ApiIntegrationSettingsClient from "@/components/features/settings/ApiIntegrationSettingsClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function ApiIntegrationSettingsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <ApiIntegrationSettingsClient />
    </AppLayout>
  );
}
