export const PRIMARY_NAV_IDS = [
  'home',
  'transactions',
  'stocks',
  'budget',
  'accounts',
  'reports',
  'calendar',
  'goals',
] as const;

export type PrimaryNavId = (typeof PRIMARY_NAV_IDS)[number];

export const DEFAULT_PRIMARY_NAV_IDS: PrimaryNavId[] = [
  'home',
  'transactions',
  'budget',
  'accounts',
];

export function primaryNavigationStorageKey(userId: string): string {
  const userScope = encodeURIComponent(userId.trim() || 'anonymous');
  return `assetpilot.primary-navigation.v1.${userScope}`;
}

const primaryNavIdSet = new Set<string>(PRIMARY_NAV_IDS);

/** Keep four unique, supported destinations while retaining a user's saved order. */
export function normalizePrimaryNavIds(value: unknown): PrimaryNavId[] {
  const candidate = Array.isArray(value)
    ? value
    : value && typeof value === 'object' && Array.isArray((value as { destinationIds?: unknown }).destinationIds)
      ? (value as { destinationIds: unknown[] }).destinationIds
      : [];
  const unique = [...new Set(candidate.filter((id): id is PrimaryNavId =>
    typeof id === 'string' && primaryNavIdSet.has(id),
  ))].slice(0, 4);
  return [
    ...unique,
    ...DEFAULT_PRIMARY_NAV_IDS.filter(id => !unique.includes(id)),
  ].slice(0, 4);
}

export function parsePrimaryNavIds(raw: unknown): PrimaryNavId[] {
  if (typeof raw !== 'string' || !raw.trim()) return [...DEFAULT_PRIMARY_NAV_IDS];
  try {
    return normalizePrimaryNavIds(JSON.parse(raw));
  } catch {
    return [...DEFAULT_PRIMARY_NAV_IDS];
  }
}
