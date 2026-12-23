import AppLayout from "@/components/layout/AppLayout";
import PortfolioClient from "@/components/features/stocks/PortfolioClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function PortfolioPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <PortfolioClient />
    </AppLayout>
  );
}
