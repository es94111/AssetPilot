import AppLayout from "@/components/layout/AppLayout";
import StockSettingsClient from "@/components/features/stocks/StockSettingsClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function StockSettingsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <StockSettingsClient />
    </AppLayout>
  );
}
