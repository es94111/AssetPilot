import '../../l10n.dart';

// 操作紀錄裡的代號換成白話，鍵和網頁的 `ui.admin.audit` 相同。
// 代號裡的符號都換成底線（見 `wordKey`），沒有對應的說法時是空字串。

/// 做了什麼。
String auditActions(String code) => switch (code) {
  'export_accounts' => trKey('uiAdminAuditActionsExportAccounts'),
  'import_accounts' => trKey('uiAdminAuditActionsImportAccounts'),
  'export_categories' => trKey('uiAdminAuditActionsExportCategories'),
  'import_categories' => trKey('uiAdminAuditActionsImportCategories'),
  'export_transactions' => trKey('uiAdminAuditActionsExportTransactions'),
  'import_transactions' => trKey('uiAdminAuditActionsImportTransactions'),
  'export_reports' => trKey('uiAdminAuditActionsExportReports'),
  'export_stock_transactions' => trKey(
    'uiAdminAuditActionsExportStockTransactions',
  ),
  'import_stock_transactions' => trKey(
    'uiAdminAuditActionsImportStockTransactions',
  ),
  'export_stock_dividends' => trKey('uiAdminAuditActionsExportStockDividends'),
  'import_stock_dividends' => trKey('uiAdminAuditActionsImportStockDividends'),
  'export_stock_performance' => trKey(
    'uiAdminAuditActionsExportStockPerformance',
  ),
  'export_data_bundle' => trKey('uiAdminAuditActionsExportDataBundle'),
  'restore_data_bundle' => trKey('uiAdminAuditActionsRestoreDataBundle'),
  'download_backup' => trKey('uiAdminAuditActionsDownloadBackup'),
  'restore_backup' => trKey('uiAdminAuditActionsRestoreBackup'),
  'restore_failed' => trKey('uiAdminAuditActionsRestoreFailed'),
  'mega_s4_backup' => trKey('uiAdminAuditActionsMegaS4Backup'),
  'mega_s4_config_update' => trKey('uiAdminAuditActionsMegaS4ConfigUpdate'),
  'restic_backup_requested' => trKey(
    'uiAdminAuditActionsResticBackupRequested',
  ),
  'restic_backup_settings_update' => trKey(
    'uiAdminAuditActionsResticBackupSettingsUpdate',
  ),
  'user_timezone_update' => trKey('uiAdminAuditActionsUserTimezoneUpdate'),
  'admin_user_create' => trKey('uiAdminAuditActionsAdminUserCreate'),
  'admin_user_role_change' => trKey('uiAdminAuditActionsAdminUserRoleChange'),
  'admin_user_delete' => trKey('uiAdminAuditActionsAdminUserDelete'),
  'admin_user_password_reset' => trKey(
    'uiAdminAuditActionsAdminUserPasswordReset',
  ),
  'admin_system_settings_update' => trKey(
    'uiAdminAuditActionsAdminSystemSettingsUpdate',
  ),
  'admin_notification_ai_update' => trKey(
    'uiAdminAuditActionsAdminNotificationAiUpdate',
  ),
  'admin_audit_purge' => trKey('uiAdminAuditActionsAdminAuditPurge'),
  'admin_audit_retention_update' => trKey(
    'uiAdminAuditActionsAdminAuditRetentionUpdate',
  ),
  'admin_login_audit_delete' => trKey(
    'uiAdminAuditActionsAdminLoginAuditDelete',
  ),
  'admin_login_audit_batch_delete' => trKey(
    'uiAdminAuditActionsAdminLoginAuditBatchDelete',
  ),
  'admin_cert_deploy' => trKey('uiAdminAuditActionsAdminCertDeploy'),
  'admin_cert_delete' => trKey('uiAdminAuditActionsAdminCertDelete'),
  'admin_server_time_update' => trKey(
    'uiAdminAuditActionsAdminServerTimeUpdate',
  ),
  'admin_keyring_rotation_settings_update' => trKey(
    'uiAdminAuditActionsAdminKeyringRotationSettingsUpdate',
  ),
  'admin_keyring_rotation_pause' => trKey(
    'uiAdminAuditActionsAdminKeyringRotationPause',
  ),
  'admin_keyring_rotation_resume' => trKey(
    'uiAdminAuditActionsAdminKeyringRotationResume',
  ),
  'keyring_rotation_completed' => trKey(
    'uiAdminAuditActionsKeyringRotationCompleted',
  ),
  'keyring_rotation_paused' => trKey(
    'uiAdminAuditActionsKeyringRotationPaused',
  ),
  'compress_transaction_photos' => trKey(
    'uiAdminAuditActionsCompressTransactionPhotos',
  ),
  'encrypt_transaction_photos' => trKey(
    'uiAdminAuditActionsEncryptTransactionPhotos',
  ),
  'upload_transaction_photo' => trKey(
    'uiAdminAuditActionsUploadTransactionPhoto',
  ),
  'delete_transaction_photo' => trKey(
    'uiAdminAuditActionsDeleteTransactionPhoto',
  ),
  'receipt_ocr' => trKey('uiAdminAuditActionsReceiptOcr'),
  'account_self_delete' => trKey('uiAdminAuditActionsAccountSelfDelete'),
  'account_password_change' => trKey(
    'uiAdminAuditActionsAccountPasswordChange',
  ),
  'recovery_session_start' => trKey('uiAdminAuditActionsRecoverySessionStart'),
  'recovery_complete' => trKey('uiAdminAuditActionsRecoveryComplete'),
  'api_token_create' => trKey('uiAdminAuditActionsApiTokenCreate'),
  'api_token_revoke' => trKey('uiAdminAuditActionsApiTokenRevoke'),
  'webhook_subscription_create' => trKey(
    'uiAdminAuditActionsWebhookSubscriptionCreate',
  ),
  'webhook_subscription_update' => trKey(
    'uiAdminAuditActionsWebhookSubscriptionUpdate',
  ),
  'webhook_subscription_delete' => trKey(
    'uiAdminAuditActionsWebhookSubscriptionDelete',
  ),
  'mcp_query' => trKey('uiAdminAuditActionsMcpQuery'),
  'mcp_create_transaction' => trKey('uiAdminAuditActionsMcpCreateTransaction'),
  'mcp_update_transaction_note' => trKey(
    'uiAdminAuditActionsMcpUpdateTransactionNote',
  ),
  'mcp_create_credit_card_repayment' => trKey(
    'uiAdminAuditActionsMcpCreateCreditCardRepayment',
  ),
  'restore_ai_created_transaction' => trKey(
    'uiAdminAuditActionsRestoreAiCreatedTransaction',
  ),
  'restore_ai_modified_note' => trKey(
    'uiAdminAuditActionsRestoreAiModifiedNote',
  ),
  'import_reconciliation' => trKey('uiAdminAuditActionsImportReconciliation'),
  'delete_reconciliation_profile' => trKey(
    'uiAdminAuditActionsDeleteReconciliationProfile',
  ),
  'recurring_generated' => trKey('uiAdminAuditActionsRecurringGenerated'),
  'stock_recurring_generated' => trKey(
    'uiAdminAuditActionsStockRecurringGenerated',
  ),
  'denied_read_only' => trKey('uiAdminAuditActionsDeniedReadOnly'),
  'invitation_accepted' => trKey('uiAdminAuditActionsInvitationAccepted'),
  'invitation_revoked' => trKey('uiAdminAuditActionsInvitationRevoked'),
  'ledger_created' => trKey('uiAdminAuditActionsLedgerCreated'),
  'ledger_ownership_transferred' => trKey(
    'uiAdminAuditActionsLedgerOwnershipTransferred',
  ),
  'api_token_update' => trKey('uiAdminAuditActionsApiTokenUpdate'),
  'mcp_connection_update' => trKey('uiAdminAuditActionsMcpConnectionUpdate'),
  'mcp_credential_update' => trKey('uiAdminAuditActionsMcpCredentialUpdate'),
  'recovery_codes_generate' => trKey(
    'uiAdminAuditActionsRecoveryCodesGenerate',
  ),
  'recovery_codes_regenerate' => trKey(
    'uiAdminAuditActionsRecoveryCodesRegenerate',
  ),
  'setup_challenge' => trKey('uiAdminAuditActionsSetupChallenge'),
  'setup_complete' => trKey('uiAdminAuditActionsSetupComplete'),
  'ledger_delete' => trKey('uiAdminAuditActionsLedgerDelete'),
  _ => '',
};

/// 結果。
String auditWordsOfResult(String code) => switch (code) {
  'success' => trKey('uiAdminAuditResultsSuccess'),
  'failed' => trKey('uiAdminAuditResultsFailed'),
  'rolled_back' => trKey('uiAdminAuditResultsRolledBack'),
  'failure' => trKey('uiAdminAuditResultsFailure'),
  'cancelled' => trKey('uiAdminAuditResultsCancelled'),
  _ => '',
};

/// 角色。
String auditRoles(String code) => switch (code) {
  'user' => trKey('uiAdminAuditRolesUser'),
  'readonly' => trKey('uiAdminAuditRolesReadonly'),
  'super' => trKey('uiAdminAuditRolesSuper'),
  'super_admin' => trKey('uiAdminAuditRolesSuperAdmin'),
  'admin' => trKey('uiAdminAuditRolesAdmin'),
  'system' => trKey('uiAdminAuditRolesSystem'),
  _ => '',
};

/// 改了哪些設定。
String auditFields(String code) => switch (code) {
  'publicRegistration' => trKey('uiAdminAuditFieldsPublicRegistration'),
  'allowedRegistrationEmails' => trKey(
    'uiAdminAuditFieldsAllowedRegistrationEmails',
  ),
  'adminIpAllowlist' => trKey('uiAdminAuditFieldsAdminIpAllowlist'),
  'routeAuditMode' => trKey('uiAdminAuditFieldsRouteAuditMode'),
  'transactionPhotoStorage' => trKey(
    'uiAdminAuditFieldsTransactionPhotoStorage',
  ),
  'transactionPhotoMaxBytes' => trKey(
    'uiAdminAuditFieldsTransactionPhotoMaxBytes',
  ),
  'stockAutoUpdateEnabled' => trKey('uiAdminAuditFieldsStockAutoUpdateEnabled'),
  'stockAutoUpdateIntervalMin' => trKey(
    'uiAdminAuditFieldsStockAutoUpdateIntervalMin',
  ),
  'expectedInstanceCount' => trKey('uiAdminAuditFieldsExpectedInstanceCount'),
  'backupConfirmation' => trKey('uiAdminAuditFieldsBackupConfirmation'),
  'scheduleSettings' => trKey('uiAdminAuditFieldsScheduleSettings'),
  'resumed' => trKey('uiAdminAuditFieldsResumed'),
  'paused' => trKey('uiAdminAuditFieldsPaused'),
  _ => '',
};

/// 細節欄位的名稱。
String auditMeta(String code) => switch (code) {
  'target_email' => trKey('uiAdminAuditMetaTargetEmail'),
  'target_user_id' => trKey('uiAdminAuditMetaTargetUserId'),
  'was_admin' => trKey('uiAdminAuditMetaWasAdmin'),
  'is_admin' => trKey('uiAdminAuditMetaIsAdmin'),
  'old_role' => trKey('uiAdminAuditMetaOldRole'),
  'new_role' => trKey('uiAdminAuditMetaNewRole'),
  'changed_fields' => trKey('uiAdminAuditMetaChangedFields'),
  'setting' => trKey('uiAdminAuditMetaSetting'),
  'cert_type' => trKey('uiAdminAuditMetaCertType'),
  'deleted_count' => trKey('uiAdminAuditMetaDeletedCount'),
  'requested_count' => trKey('uiAdminAuditMetaRequestedCount'),
  'scope' => trKey('uiAdminAuditMetaScope'),
  'log_id' => trKey('uiAdminAuditMetaLogId'),
  'self' => trKey('uiAdminAuditMetaSelf'),
  'filename' => trKey('uiAdminAuditMetaFilename'),
  'format' => trKey('uiAdminAuditMetaFormat'),
  'rows' => trKey('uiAdminAuditMetaRows'),
  'imported' => trKey('uiAdminAuditMetaImported'),
  'skipped' => trKey('uiAdminAuditMetaSkipped'),
  'errors' => trKey('uiAdminAuditMetaErrors'),
  'warnings' => trKey('uiAdminAuditMetaWarnings'),
  'byte_size' => trKey('uiAdminAuditMetaByteSize'),
  'transaction_summary' => trKey('uiAdminAuditMetaTransactionSummary'),
  'mcp_credential_id' => trKey('uiAdminAuditMetaMcpCredentialId'),
  'mcp_credential_name' => trKey('uiAdminAuditMetaMcpCredentialName'),
  'retention_days' => trKey('uiAdminAuditMetaRetentionDays'),
  'cutoff' => trKey('uiAdminAuditMetaCutoff'),
  'failure_reason' => trKey('uiAdminAuditMetaFailureReason'),
  'failure_stage' => trKey('uiAdminAuditMetaFailureStage'),
  'before_restore_path' => trKey('uiAdminAuditMetaBeforeRestorePath'),
  'bucket' => trKey('uiAdminAuditMetaBucket'),
  'object_key' => trKey('uiAdminAuditMetaObjectKey'),
  'endpoint' => trKey('uiAdminAuditMetaEndpoint'),
  'region' => trKey('uiAdminAuditMetaRegion'),
  'storage' => trKey('uiAdminAuditMetaStorage'),
  'purpose' => trKey('uiAdminAuditMetaPurpose'),
  'rotation_id' => trKey('uiAdminAuditMetaRotationId'),
  'error_code' => trKey('uiAdminAuditMetaErrorCode'),
  'enabled' => trKey('uiAdminAuditMetaEnabled'),
  'interval_hours' => trKey('uiAdminAuditMetaIntervalHours'),
  'minimum_snapshots' => trKey('uiAdminAuditMetaMinimumSnapshots'),
  'date_from' => trKey('uiAdminAuditMetaDateFrom'),
  'date_to' => trKey('uiAdminAuditMetaDateTo'),
  'api_token_name' => trKey('uiAdminAuditMetaApiTokenName'),
  'api_token_scopes' => trKey('uiAdminAuditMetaApiTokenScopes'),
  'webhook_url' => trKey('uiAdminAuditMetaWebhookUrl'),
  'webhook_events' => trKey('uiAdminAuditMetaWebhookEvents'),
  'provider' => trKey('uiAdminAuditMetaProvider'),
  'status' => trKey('uiAdminAuditMetaStatus'),
  'source' => trKey('uiAdminAuditMetaSource'),
  'path' => trKey('uiAdminAuditMetaPath'),
  'recovery_code_count' => trKey('uiAdminAuditMetaRecoveryCodeCount'),
  'removed_passkey_count' => trKey('uiAdminAuditMetaRemovedPasskeyCount'),
  'revoked_session_count' => trKey('uiAdminAuditMetaRevokedSessionCount'),
  'revoked_api_token_count' => trKey('uiAdminAuditMetaRevokedApiTokenCount'),
  'revoked_ai_connection_count' => trKey(
    'uiAdminAuditMetaRevokedAiConnectionCount',
  ),
  'unlinked_google' => trKey('uiAdminAuditMetaUnlinkedGoogle'),
  'unlinked_apple' => trKey('uiAdminAuditMetaUnlinkedApple'),
  'disabled_webhook_count' => trKey('uiAdminAuditMetaDisabledWebhookCount'),
  'removed_push_subscription_count' => trKey(
    'uiAdminAuditMetaRemovedPushSubscriptionCount',
  ),
  'ledger_name' => trKey('uiAdminAuditMetaLedgerName'),
  'ledger_id' => trKey('uiAdminAuditMetaLedgerId'),
  'transaction_id' => trKey('uiAdminAuditMetaTransactionId'),
  'linked_transaction_id' => trKey('uiAdminAuditMetaLinkedTransactionId'),
  'attachment_id' => trKey('uiAdminAuditMetaAttachmentId'),
  'mime_type' => trKey('uiAdminAuditMetaMimeType'),
  'repayment_summary_id' => trKey('uiAdminAuditMetaRepaymentSummaryId'),
  'api_token_id' => trKey('uiAdminAuditMetaApiTokenId'),
  'webhook_subscription_id' => trKey('uiAdminAuditMetaWebhookSubscriptionId'),
  'webhook_delivery_id' => trKey('uiAdminAuditMetaWebhookDeliveryId'),
  'webhook_event_type' => trKey('uiAdminAuditMetaWebhookEventType'),
  'webhook_status' => trKey('uiAdminAuditMetaWebhookStatus'),
  'reconciliation_session_id' => trKey(
    'uiAdminAuditMetaReconciliationSessionId',
  ),
  'reconciliation_profile_id' => trKey(
    'uiAdminAuditMetaReconciliationProfileId',
  ),
  'source_format' => trKey('uiAdminAuditMetaSourceFormat'),
  'source_kind' => trKey('uiAdminAuditMetaSourceKind'),
  'statement_total' => trKey('uiAdminAuditMetaStatementTotal'),
  'ledger_total' => trKey('uiAdminAuditMetaLedgerTotal'),
  'matched' => trKey('uiAdminAuditMetaMatched'),
  'ledger_only' => trKey('uiAdminAuditMetaLedgerOnly'),
  'statement_only' => trKey('uiAdminAuditMetaStatementOnly'),
  'amount_mismatch' => trKey('uiAdminAuditMetaAmountMismatch'),
  'reason' => trKey('uiAdminAuditMetaReason'),
  'fields' => trKey('uiAdminAuditMetaFields'),
  'run_id' => trKey('uiAdminAuditMetaRunId'),
  'backup_path' => trKey('uiAdminAuditMetaBackupPath'),
  'unknown_columns' => trKey('uiAdminAuditMetaUnknownColumns'),
  'filter_params' => trKey('uiAdminAuditMetaFilterParams'),
  'normalized_path' => trKey('uiAdminAuditMetaNormalizedPath'),
  'next' => trKey('uiAdminAuditMetaNext'),
  'raw_url' => trKey('uiAdminAuditMetaRawUrl'),
  'pattern' => trKey('uiAdminAuditMetaPattern'),
  _ => '',
};
