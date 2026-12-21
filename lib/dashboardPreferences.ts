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

const DEFAULT_HIDDEN_DASHBOARD_MODULES: DashboardModuleId[] = [
  'attention',
  'whyChanged',
  'cashOutlook',
  'savingsScenario',
  'goalReminders',
  'portfolioHealth',
  'incomeRecent',
];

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
  hiddenModules: [...DEFAULT_HIDDEN_DASHBOARD_MODULES],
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
    : value == null
      ? [...DEFAULT_HIDDEN_DASHBOARD_MODULES]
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
  const value = parseDashboardLayoutObjectOrNull(raw);
  if (!value) return null;
  // Every layout saved by the previous settings API carries both arrays. The
  // `{}` column default (and any other array-less object) is not a saved
  // preference, so it falls back to the current first-run defaults.
  if (!Array.isArray(value.moduleOrder) && !Array.isArray(value.hiddenModules)) return null;
  return normalizeDashboardLayout(value);
}

function parseDashboardLayoutObjectOrNull(raw: unknown): Record<string, unknown> | null {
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
  return value as Record<string, unknown>;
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
  const local = parseDashboardLayoutCookieOrNull(localCookieValue);
  if (local) return local;

  const legacy = parseDashboardLayoutOrNull(legacyDatabaseValue);
  if (!legacy) return normalizeDashboardLayout(null);
  const legacyValue = parseDashboardLayoutObjectOrNull(legacyDatabaseValue)!;
  const requestedOrder = Array.isArray(legacyValue.moduleOrder)
    ? legacyValue.moduleOrder.filter((id): id is DashboardModuleId =>
      typeof id === 'string' && moduleIdSet.has(id),
    )
    : [];
  const uniqueRequestedOrder = [...new Set(requestedOrder)];
  const hasCurrentModuleOrder = uniqueRequestedOrder.some(id =>
    id === 'summary' || id === 'heatmap' || id === 'recent',
  );
  if (hasCurrentModuleOrder) return legacy;

  const moduleOrder = [
    'summary' as const,
    ...uniqueRequestedOrder.flatMap(id => id === 'incomeRecent'
      ? ['incomeRecent' as const, 'recent' as const]
      : [id]),
  ];
  const orderedModuleIds = [...new Set(moduleOrder)];
  const hiddenModules = new Set(legacy.hiddenModules);
  if (hiddenModules.has('incomeRecent')) hiddenModules.add('recent');

  return {
    version: 3,
    moduleOrder: [
      ...orderedModuleIds,
      ...DASHBOARD_MODULE_IDS.filter(id => !orderedModuleIds.includes(id)),
    ],
    hiddenModules: [...hiddenModules],
  };
}
