// 由 tools/generate-design-tokens.mjs 從 shared/design/account-kinds.json 產生，不要手改。
/** 清單的分組，順序就是畫面的順序。停用的信用卡一律在 inactive。 */
export type AccountGroupId = 'cash' | 'cards' | 'securities' | 'other' | 'inactive';
export type AccountKindId = 'bank' | 'cash' | 'virtual_wallet' | 'credit_card' | 'securities';
/** Lucide 的圖示名稱。 */
export type AccountKindIcon = 'landmark' | 'banknote' | 'smartphone' | 'credit-card' | 'chart-line' | 'circle-ellipsis';
export interface AccountKindStyle { id: AccountKindId | 'other'; group: AccountGroupId; icon: AccountKindIcon; /** 分類色 1～10，0 是「其他」。 */ tone: 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 }

export const ACCOUNT_GROUPS: readonly AccountGroupId[] = ['cash', 'cards', 'securities', 'other', 'inactive'];
/** 順序就是選單與清單的順序。 */
export const ACCOUNT_KINDS: readonly (AccountKindStyle & { id: AccountKindId })[] = [
  { id: 'bank', group: 'cash', icon: 'landmark', tone: 9 },
  { id: 'cash', group: 'cash', icon: 'banknote', tone: 7 },
  { id: 'virtual_wallet', group: 'cash', icon: 'smartphone', tone: 2 },
  { id: 'credit_card', group: 'cards', icon: 'credit-card', tone: 4 },
  { id: 'securities', group: 'securities', icon: 'chart-line', tone: 1 },
];
/** 舊資料裡不認得的種類。 */
export const OTHER_ACCOUNT_KIND: AccountKindStyle = { id: 'other', group: 'other', icon: 'circle-ellipsis', tone: 0 };
