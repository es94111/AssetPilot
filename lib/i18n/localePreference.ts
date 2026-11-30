import { NextResponse } from 'next/server';
import { acceptsLocaleInput, DEFAULT_LOCALE, LOCALE_COOKIE } from './config';

// 兩個舊版語系端點共用輸入規則與原有的回應格式。
export async function updateLocalePreference(request: Request, persist?: () => void) {
  let body: { locale?: unknown } | null;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ error: '無效的請求內容' }, { status: 400 });
  }
  if (!acceptsLocaleInput(body?.locale)) {
    return NextResponse.json({ error: '不支援的語言' }, { status: 400 });
  }

  persist?.();
  const response = NextResponse.json({ ok: true, locale: DEFAULT_LOCALE });
  response.cookies.set(LOCALE_COOKIE, DEFAULT_LOCALE, {
    path: '/',
    maxAge: 60 * 60 * 24 * 365,
    sameSite: 'lax',
  });
  return response;
}
