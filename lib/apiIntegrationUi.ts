// lib/apiIntegrationUi.ts — API Token／Webhook 設定頁的零相依 UI 邏輯（issue #273）
//
// scope 與 event 的權威清單在伺服器（server/internal/apitoken 與 webhooks），
// 這裡重述一份，由 server/internal/routes 的 TestWebOptionsMatchServer 核對兩邊一致。
// tests/lib/apiIntegrationUi.test.ts 驗證每個 labelKey 都存在於 zh-TW 字典。

export type ApiTokenScope =
  | 'transactions:read'
  | 'transactions:write'
  | 'accounts:read'
  | 'accounts:write'
  | 'categories:read'
  | 'categories:write'
  | 'invoices:read'
  | 'invoices:write'
  | 'invoices:sync'
  | 'invoices:settings:write'
  | 'webhooks:manage'
  | 'planning:read'
  | 'planning:write'
  | 'activity:read'
  | 'activity:write'
  | 'recurring:write'
  | 'investments:read'
  | 'investments:write'
  | 'reports:read'
  | 'rates:read'
  | 'rates:write'
  | 'reconciliation:read'
  | 'reconciliation:write'
  | 'batch:write'
  | 'attachments:read'
  | 'attachments:write'
  | 'exports:read'
  | 'receipts:recognize';

export type WebhookEvent = 'transaction.created' | 'transaction.updated' | 'transaction.deleted';

export type TokenStatus = 'active' | 'expired' | 'revoked';

export type DeliveryStatus = 'pending' | 'success' | 'failed';

export interface IntegrationOption<T extends string> {
  value: T;
  /** i18n dot-path（settings.apiIntegration.*）。 */
  labelKey: string;
}

/** 對應 apitoken.Scopes()，順序即 UI 顯示順序。 */
export const API_TOKEN_SCOPE_OPTIONS: readonly IntegrationOption<ApiTokenScope>[] = [
  { value: 'transactions:read', labelKey: 'settings.apiIntegration.scope.transactionsRead' },
  { value: 'transactions:write', labelKey: 'settings.apiIntegration.scope.transactionsWrite' },
  { value: 'accounts:read', labelKey: 'settings.apiIntegration.scope.accountsRead' },
  { value: 'accounts:write', labelKey: 'settings.apiIntegration.scope.accountsWrite' },
  { value: 'categories:read', labelKey: 'settings.apiIntegration.scope.categoriesRead' },
  { value: 'categories:write', labelKey: 'settings.apiIntegration.scope.categoriesWrite' },
  { value: 'invoices:read', labelKey: 'settings.apiIntegration.scope.invoicesRead' },
  { value: 'invoices:write', labelKey: 'settings.apiIntegration.scope.invoicesWrite' },
  { value: 'invoices:sync', labelKey: 'settings.apiIntegration.scope.invoicesSync' },
  { value: 'invoices:settings:write', labelKey: 'settings.apiIntegration.scope.invoicesSettingsWrite' },
  { value: 'webhooks:manage', labelKey: 'settings.apiIntegration.scope.webhooksManage' },
  { value: 'planning:read', labelKey: 'settings.apiIntegration.scope.planningRead' },
  { value: 'planning:write', labelKey: 'settings.apiIntegration.scope.planningWrite' },
  { value: 'activity:read', labelKey: 'settings.apiIntegration.scope.activityRead' },
  { value: 'activity:write', labelKey: 'settings.apiIntegration.scope.activityWrite' },
  { value: 'recurring:write', labelKey: 'settings.apiIntegration.scope.recurringWrite' },
  { value: 'investments:read', labelKey: 'settings.apiIntegration.scope.investmentsRead' },
  { value: 'investments:write', labelKey: 'settings.apiIntegration.scope.investmentsWrite' },
  { value: 'reports:read', labelKey: 'settings.apiIntegration.scope.reportsRead' },
  { value: 'rates:read', labelKey: 'settings.apiIntegration.scope.ratesRead' },
  { value: 'rates:write', labelKey: 'settings.apiIntegration.scope.ratesWrite' },
  { value: 'reconciliation:read', labelKey: 'settings.apiIntegration.scope.reconciliationRead' },
  { value: 'reconciliation:write', labelKey: 'settings.apiIntegration.scope.reconciliationWrite' },
  { value: 'batch:write', labelKey: 'settings.apiIntegration.scope.batchWrite' },
  { value: 'attachments:read', labelKey: 'settings.apiIntegration.scope.filesRead' },
  { value: 'attachments:write', labelKey: 'settings.apiIntegration.scope.filesWrite' },
  { value: 'exports:read', labelKey: 'settings.apiIntegration.scope.exportRead' },
  { value: 'receipts:recognize', labelKey: 'settings.apiIntegration.scope.receiptsRecognize' },
];

/** 對應 webhooks.Event，順序即 UI 顯示順序。 */
export const WEBHOOK_EVENT_OPTIONS: readonly IntegrationOption<WebhookEvent>[] = [
  { value: 'transaction.created', labelKey: 'settings.apiIntegration.event.created' },
  { value: 'transaction.updated', labelKey: 'settings.apiIntegration.event.updated' },
  { value: 'transaction.deleted', labelKey: 'settings.apiIntegration.event.deleted' },
];

/**
 * 新 Token 的預設 scope：僅讀取交易。
 * 後端要求至少一個 scope，預設採最小權限讓使用者必須主動勾選寫入能力。
 */
export function defaultApiTokenScopes(): ApiTokenScope[] {
  return ['transactions:read'];
}

/** 新 Token 到期時間預設值（90 天後）的 datetime-local 輸入值（本地時間）。 */
export function defaultTokenExpiresAtInputValue(now: Date = new Date()): string {
  const target = new Date(now.getTime() + 90 * 24 * 60 * 60 * 1000);
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${target.getFullYear()}-${pad(target.getMonth() + 1)}-${pad(target.getDate())}T${pad(target.getHours())}:${pad(target.getMinutes())}`;
}

/** 新 Webhook 訂閱的預設事件：全部（後端未指定時亦預設全訂閱）。 */
export function defaultWebhookEvents(): WebhookEvent[] {
  return WEBHOOK_EVENT_OPTIONS.map((option) => option.value);
}

/**
 * 切換勾選狀態，並固定回傳 canonical 順序（依 all 的排列），
 * 讓送往 API 的陣列與後端定義順序一致、也讓列表顯示穩定。
 */
export function toggleOption<T extends string>(
  selected: readonly T[],
  value: T,
  all: readonly T[],
): T[] {
  const next = new Set<T>(selected);
  if (next.has(value)) {
    next.delete(value);
  } else {
    next.add(value);
  }
  return all.filter((item) => next.has(item));
}

/**
 * 把 API 回應的字串陣列轉成可勾選的選項：只保留已知值，並依 `all` 的
 * canonical 順序回傳（後端可能回傳未知或亂序的值）。
 */
export function intersectKnown<T extends string>(values: readonly string[], all: readonly T[]): T[] {
  return all.filter((value) => values.includes(value));
}

export function tokenStatusLabelKey(status: string): string | null {
  switch (status) {
    case 'active':
      return 'settings.apiIntegration.tokenStatusActive';
    case 'expired':
      return 'settings.apiIntegration.tokenStatusExpired';
    case 'revoked':
      return 'settings.apiIntegration.tokenStatusRevoked';
    default:
      return null;
  }
}

export function deliveryStatusLabelKey(status: string): string | null {
  switch (status) {
    case 'pending':
      return 'settings.apiIntegration.deliveryStatusPending';
    case 'success':
      return 'settings.apiIntegration.deliveryStatusSuccess';
    case 'failed':
      return 'settings.apiIntegration.deliveryStatusFailed';
    default:
      return null;
  }
}

export function webhookEventLabelKey(event: string): string | null {
  const found = WEBHOOK_EVENT_OPTIONS.find((option) => option.value === event);
  return found ? found.labelKey : null;
}

export function webhookActiveLabelKey(active: boolean): string {
  return active
    ? 'settings.apiIntegration.webhookEnabled'
    : 'settings.apiIntegration.webhookDisabled';
}
