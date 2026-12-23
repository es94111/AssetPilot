import AppLayout from "@/components/layout/AppLayout";
import TagsClient from "@/components/features/tags/TagsClient";
import { requireServerAuth } from "@/lib/serverAuth";

export default async function TagsPage() {
  await requireServerAuth();
  return (
    <AppLayout>
      <TagsClient />
    </AppLayout>
  );
}
