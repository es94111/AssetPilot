import { NextRequest, NextResponse } from 'next/server';
import { requireAuth } from '../../../../../lib/apiHelpers';
import { dashboardLayoutCookieName } from '../../../../../lib/dashboardPreferenceCookies';
import { readDashboardLayoutPreferenceState } from '../../../../../lib/readDashboardLayoutPreference';
import {
  normalizeDashboardLayout,
  serializeDashboardLayoutCookie,
} from '../../../../../lib/dashboardPreferences';

export async function GET(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const preference = readDashboardLayoutPreferenceState(
    auth.actorUserId,
    request.cookies.get(dashboardLayoutCookieName(auth.actorUserId))?.value,
  );
  return NextResponse.json(
    preference,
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
  const expected = body.expectedUpdatedAt ?? body.expected_updated_at;
  if (!Number.isFinite(Number(expected)) || Number(expected) < 0) {
    return NextResponse.json(
      { error: 'ValidationError', field: 'expectedUpdatedAt', message: 'Dashboard version is required' },
      { status: 400, headers: { 'Cache-Control': 'private, no-store' } },
    );
  }

  const preference = readDashboardLayoutPreferenceState(
    auth.actorUserId,
    request.cookies.get(dashboardLayoutCookieName(auth.actorUserId))?.value,
  );
  if (Number(expected) !== preference.updatedAt) {
    return NextResponse.json(
      {
        error: 'OptimisticLockConflict',
        serverUpdatedAt: preference.updatedAt,
        message: 'This dashboard changed after you opened it. Refresh and try again.',
      },
      { status: 409, headers: { 'Cache-Control': 'private, no-store' } },
    );
  }

  const updatedAt = Math.max(Date.now(), Number(expected) + 1);
  const response = NextResponse.json(
    { layout, updatedAt },
    { headers: { 'Cache-Control': 'private, no-store' } },
  );
  response.cookies.set(
    dashboardLayoutCookieName(auth.actorUserId),
    serializeDashboardLayoutCookie(layout, updatedAt),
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
