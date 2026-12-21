import { queryOne } from './db';
import {
  parseDashboardLayoutCookieStateOrNull,
  resolveDashboardLayoutPreference,
  type DashboardLayoutPreferenceState,
  type DashboardLayoutPreference,
} from './dashboardPreferences';

type LegacyDashboardSettingsRow = {
  dashboard_layout?: string | null;
  dashboard_layout_updated_at?: string | number | null;
};

export function readDashboardLayoutPreference(
  userId: string,
  localCookieValue: unknown,
): DashboardLayoutPreference {
  return readDashboardLayoutPreferenceState(userId, localCookieValue).layout;
}

export function readDashboardLayoutPreferenceState(
  userId: string,
  localCookieValue: unknown,
): DashboardLayoutPreferenceState {
  const localPreference = parseDashboardLayoutCookieStateOrNull(localCookieValue);
  if (localPreference) return localPreference;

  const row = queryOne(
    'SELECT dashboard_layout, dashboard_layout_updated_at FROM user_settings WHERE user_id = ?',
    [userId],
  ) as LegacyDashboardSettingsRow | null;
  return {
    layout: resolveDashboardLayoutPreference(null, row?.dashboard_layout),
    updatedAt: Number(row?.dashboard_layout_updated_at) || 0,
  };
}
