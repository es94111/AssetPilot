import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../../../lib/apiHelpers';
import { dashboardLayoutCookieName } from '../../../../../lib/dashboardPreferenceCookies';
import { readDashboardLayoutPreference } from '../../../../../lib/readDashboardLayoutPreference';
import {
  normalizeDashboardLayout,
  serializeDashboardLayoutCookie,
} from '../../../../../lib/dashboardPreferences';

export async function GET(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const layout = readDashboardLayoutPreference(
    auth.userId,
    request.cookies.get(dashboardLayoutCookieName(auth.userId))?.value,
  );
  return NextResponse.json(
    { layout },
    { headers: { 'Cache-Control': 'private, no-store' } },
  );
}

export async function PUT(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  if (!body?.layout || typeof body.layout !== 'object') {
    return NextResponse.json(
      { error: 'ValidationError', field: 'layout', message: 'Dashboard layout is required' },
      { status: 400 },
    );
  }

  const layout = normalizeDashboardLayout(body.layout);
  const response = NextResponse.json(
    { layout },
    { headers: { 'Cache-Control': 'private, no-store' } },
  );
  response.cookies.set(
    dashboardLayoutCookieName(auth.userId),
    serializeDashboardLayoutCookie(layout),
    {
      httpOnly: true,
      sameSite: 'lax',
      secure: process.env.NODE_ENV === 'production',
      path: '/',
      maxAge: 60 * 60 * 24 * 365,
    },
  );
  return response;
}
