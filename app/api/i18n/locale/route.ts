import { updateLocalePreference } from '@/lib/i18n/localePreference';

export async function POST(request: Request) {
  return updateLocalePreference(request);
}
