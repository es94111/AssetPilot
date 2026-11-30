import { LegalDocument } from '@/components/public/LegalDocument';
import { getTranslator } from '@/lib/i18n/getDictionary';
import { getLegalContent } from '@/lib/i18n/publicLegalContent';

export const dynamic = 'force-dynamic';

export async function generateMetadata() {
  const t = getTranslator();
  const content = getLegalContent('privacy', t);
  return {
    title: `${content.title} — AssetPilot`,
  };
}

export default async function PrivacyPage() {
  const t = getTranslator();
  return <LegalDocument content={getLegalContent('privacy', t)} />;
}
