import '../connect/connect_words.dart';

/// 權杖可以給的權限，順序就是畫面的順序。伺服器的清單在 `server/internal/apitoken`，
/// 網頁在 `lib/apiIntegrationUi.ts`，要一起改。
const List<ConnectOption> tokenScopes = [
  ('transactions:read', 'settingsApiIntegrationScopeTransactionsRead'),
  ('transactions:write', 'settingsApiIntegrationScopeTransactionsWrite'),
  ('accounts:read', 'settingsApiIntegrationScopeAccountsRead'),
  ('accounts:write', 'settingsApiIntegrationScopeAccountsWrite'),
  ('categories:read', 'settingsApiIntegrationScopeCategoriesRead'),
  ('categories:write', 'settingsApiIntegrationScopeCategoriesWrite'),
  ('invoices:read', 'settingsApiIntegrationScopeInvoicesRead'),
  ('invoices:write', 'settingsApiIntegrationScopeInvoicesWrite'),
  ('invoices:sync', 'settingsApiIntegrationScopeInvoicesSync'),
  (
    'invoices:settings:write',
    'settingsApiIntegrationScopeInvoicesSettingsWrite',
  ),
  ('webhooks:manage', 'settingsApiIntegrationScopeWebhooksManage'),
  ('planning:read', 'settingsApiIntegrationScopePlanningRead'),
  ('planning:write', 'settingsApiIntegrationScopePlanningWrite'),
  ('activity:read', 'settingsApiIntegrationScopeActivityRead'),
  ('activity:write', 'settingsApiIntegrationScopeActivityWrite'),
  ('recurring:write', 'settingsApiIntegrationScopeRecurringWrite'),
  ('investments:read', 'settingsApiIntegrationScopeInvestmentsRead'),
  ('investments:write', 'settingsApiIntegrationScopeInvestmentsWrite'),
  ('reports:read', 'settingsApiIntegrationScopeReportsRead'),
  ('rates:read', 'settingsApiIntegrationScopeRatesRead'),
  ('rates:write', 'settingsApiIntegrationScopeRatesWrite'),
  ('reconciliation:read', 'settingsApiIntegrationScopeReconciliationRead'),
  ('reconciliation:write', 'settingsApiIntegrationScopeReconciliationWrite'),
  ('batch:write', 'settingsApiIntegrationScopeBatchWrite'),
  ('attachments:read', 'settingsApiIntegrationScopeFilesRead'),
  ('attachments:write', 'settingsApiIntegrationScopeFilesWrite'),
  ('exports:read', 'settingsApiIntegrationScopeExportRead'),
  ('receipts:recognize', 'settingsApiIntegrationScopeReceiptsRecognize'),
];

final tokenReadScopes = [
  for (final scope in tokenScopes)
    if (scope.$1.endsWith(':read')) scope,
];

final tokenWriteScopes = [
  for (final scope in tokenScopes)
    if (!scope.$1.endsWith(':read')) scope,
];
