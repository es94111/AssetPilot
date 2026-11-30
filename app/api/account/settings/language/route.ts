import { NextResponse } from 'next/server';
import { requireAuth } from '@/lib/apiHelpers';
import { getDB } from '@/lib/db';
import { DEFAULT_LOCALE } from '@/lib/i18n/config';
import { updateLocalePreference } from '@/lib/i18n/localePreference';

export async function POST(request: Request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  return updateLocalePreference(request, () => {
    getDB().run(
      'UPDATE user_settings SET language = ?, updated_at = ? WHERE user_id = ?',
      [DEFAULT_LOCALE, Date.now(), auth.userId],
    );
  });
}
