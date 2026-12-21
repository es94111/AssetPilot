import { queryOne } from './db';
import {
  parseDashboardLayout,
  parseDashboardLayoutCookieOrNull,
  type DashboardLayoutPreference,
} from './dashboardPreferences';

type LegacyDashboardSettingsRow = {
  dashboard_layout?: string | null;
};

export function readDashboardLayoutPreference(
  userId: string,
  localCookieValue: unknown,
): DashboardLayoutPreference {
  const localPreference = parseDashboardLayoutCookieOrNull(localCookieValue);
  if (localPreference) return localPreference;

  const row = queryOne(
    'SELECT dashboard_layout FROM user_settings WHERE user_id = ?',
    [userId],
  ) as LegacyDashboardSettingsRow | null;
  return parseDashboardLayout(row?.dashboard_layout);
}
