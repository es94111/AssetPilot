/** 手機底部導覽中間兩格可以選的目的地。首頁、記一筆、更多固定不動。 */
export const QUICK_NAV_IDS = [
  'transactions',
  'invest',
  'accounts',
  'planning',
  'analysis',
  'calendar',
  'invoices',
  'goals',
  'recurring',
] as const;

export type QuickNavId = (typeof QUICK_NAV_IDS)[number];
export type QuickNavSlots = readonly [QuickNavId, QuickNavId];

export const DEFAULT_QUICK_NAV: QuickNavSlots = ['transactions', 'invest'];

const known = new Set<string>(QUICK_NAV_IDS);

/** 舊版最多可以選四格，名稱也不同。首頁現在固定在第一格，所以不在這裡。 */
const LEGACY_IDS: Record<string, QuickNavId> = {
  transactions: 'transactions',
  stocks: 'invest',
  budget: 'planning',
  accounts: 'accounts',
  reports: 'analysis',
  calendar: 'calendar',
  goals: 'goals',
};

const scope = (userId: string) => encodeURIComponent(userId.trim() || 'anonymous');

export function quickNavStorageKey(userId: string): string {
  return `assetpilot.quick-navigation.v2.${scope(userId)}`;
}

/** 改版前的設定。只讀不刪，退回舊版時原本的選擇還在。 */
export function legacyNavStorageKey(userId: string): string {
  return `assetpilot.primary-navigation.v1.${scope(userId)}`;
}

/** 取前兩個認得且不重複的項目，不足兩個時用預設補滿。 */
export function normalizeQuickNav(value: unknown): QuickNavSlots {
  const chosen = (Array.isArray(value) ? value : [])
    .filter((id): id is QuickNavId => typeof id === 'string' && known.has(id));
  const [first, second] = [...new Set([...chosen, ...DEFAULT_QUICK_NAV])];
  return [first, second];
}

function parseList(raw: string | null): unknown[] | null {
  if (!raw) return null;
  try {
    const value = JSON.parse(raw) as unknown;
    const list = Array.isArray(value) ? value : (value as { destinationIds?: unknown } | null)?.destinationIds;
    return Array.isArray(list) ? list : null;
  } catch {
    return null;
  }
}

/** 讀出兩格的設定。還沒存過新設定時，由舊設定轉換：拿掉首頁後的前兩個。 */
export function parseQuickNav(saved: string | null, legacy: string | null = null): QuickNavSlots {
  const current = parseList(saved);
  if (current) return normalizeQuickNav(current);
  return normalizeQuickNav((parseList(legacy) ?? []).map(id => (typeof id === 'string' && Object.hasOwn(LEGACY_IDS, id) ? LEGACY_IDS[id] : null)));
}
