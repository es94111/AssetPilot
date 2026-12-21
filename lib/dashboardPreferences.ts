export const DASHBOARD_MODULE_IDS = [
  'summary',
  'heatmap',
  'spending',
  'recent',
  'assets',
  'attention',
  'whyChanged',
  'cashOutlook',
  'savingsScenario',
  'goalReminders',
  'portfolioHealth',
  'incomeRecent',
] as const;

export type DashboardModuleId = (typeof DASHBOARD_MODULE_IDS)[number];

export interface DashboardLayoutPreference {
  version: 3;
  moduleOrder: DashboardModuleId[];
  hiddenModules: DashboardModuleId[];
}

export interface DashboardLayoutPreferenceState {
  layout: DashboardLayoutPreference;
  updatedAt: number;
}

export const DEFAULT_DASHBOARD_LAYOUT: DashboardLayoutPreference = {
  version: 3,
  moduleOrder: [...DASHBOARD_MODULE_IDS],
  hiddenModules: [],
};

export function serializeDashboardLayoutCookie(value: unknown, updatedAt = 0): string {
  const timestamp = Number(updatedAt);
  return encodeURIComponent(JSON.stringify({
    layout: normalizeDashboardLayout(value),
    updatedAt: Number.isFinite(timestamp) && timestamp >= 0 ? timestamp : 0,
  }));
}

const moduleIdSet = new Set<string>(DASHBOARD_MODULE_IDS);

export function normalizeDashboardLayout(value: unknown): DashboardLayoutPreference {
  const candidate = value && typeof value === 'object'
    ? value as { moduleOrder?: unknown; hiddenModules?: unknown }
    : {};
  const requestedOrder = Array.isArray(candidate.moduleOrder)
    ? candidate.moduleOrder.filter((id): id is DashboardModuleId => typeof id === 'string' && moduleIdSet.has(id))
    : [];
  const uniqueOrder = [...new Set(requestedOrder)];
  const moduleOrder = [
    ...uniqueOrder,
    ...DASHBOARD_MODULE_IDS.filter(id => !uniqueOrder.includes(id)),
  ];
  const requestedHidden = Array.isArray(candidate.hiddenModules)
    ? candidate.hiddenModules.filter((id): id is DashboardModuleId => typeof id === 'string' && moduleIdSet.has(id))
    : [];

  return {
    version: 3,
    moduleOrder,
    hiddenModules: [...new Set(requestedHidden)],
  };
}

export function parseDashboardLayout(raw: unknown): DashboardLayoutPreference {
  return parseDashboardLayoutOrNull(raw) ?? normalizeDashboardLayout(null);
}

function parseDashboardLayoutOrNull(raw: unknown): DashboardLayoutPreference | null {
  let value = raw;
  if (typeof raw === 'string') {
    if (!raw.trim()) return null;
    try {
      value = JSON.parse(raw);
    } catch {
      return null;
    }
  }
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  return normalizeDashboardLayout(value);
}

export function parseDashboardLayoutCookieOrNull(raw: unknown): DashboardLayoutPreference | null {
  return parseDashboardLayoutCookieStateOrNull(raw)?.layout ?? null;
}

export function parseDashboardLayoutCookieStateOrNull(
  raw: unknown,
): DashboardLayoutPreferenceState | null {
  if (typeof raw !== 'string' || !raw.trim()) return null;
  try {
    const decoded = decodeURIComponent(raw);
    let value: unknown;
    try {
      value = JSON.parse(decoded);
    } catch {
      return null;
    }
    if (!value || typeof value !== 'object' || Array.isArray(value)) return null;

    const candidate = value as { layout?: unknown; updatedAt?: unknown };
    if (Object.prototype.hasOwnProperty.call(candidate, 'layout')) {
      const layout = parseDashboardLayoutOrNull(candidate.layout);
      const updatedAt = Number(candidate.updatedAt);
      if (!layout || !Number.isFinite(updatedAt) || updatedAt < 0) return null;
      return { layout, updatedAt };
    }

    // Accept layout-only cookies written by the earlier local preference format.
    const layout = parseDashboardLayoutOrNull(value);
    return layout ? { layout, updatedAt: 0 } : null;
  } catch {
    return null;
  }
}

export function parseDashboardLayoutCookie(raw: unknown): DashboardLayoutPreference {
  return parseDashboardLayoutCookieOrNull(raw) ?? normalizeDashboardLayout(null);
}

export function resolveDashboardLayoutPreference(
  localCookieValue: unknown,
  legacyDatabaseValue: unknown,
): DashboardLayoutPreference {
  return parseDashboardLayoutCookieOrNull(localCookieValue)
    ?? parseDashboardLayout(legacyDatabaseValue);
}
