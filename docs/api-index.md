# 以 API Token 操作 AssetPilot

由 [公開 API 契約](../asset_openapi.yaml) 產生。使用方式見[操作手冊](ledger-api.md)。
每一列列出的權限必須同時具備。MCP 欄是本機工具名稱，遠端連線另見[遠端工具](mcp-tools.md)。

| 操作 | 方法與路徑 | 必要權限 | 本機 MCP |
|---|---|---|---|
| 查詢帳戶清單（需 scope：accounts:read） | `GET /api/v1/accounts` | accounts:read | `getV1Accounts` |
| 新增支付帳戶（需 scope：accounts:write） | `POST /api/v1/accounts` | accounts:write | `createV1Account` |
| 更新帳戶（需 scope：accounts:write） | `PATCH /api/v1/accounts/{id}` | accounts:write | `updateV1Account` |
| 刪除帳戶（需 scope：accounts:write） | `DELETE /api/v1/accounts/{id}` | accounts:write | `deleteV1Account` |
| 查詢預算清單（唯讀，需 scope：transactions:read） | `GET /api/v1/budgets` | transactions:read | `getV1Budgets` |
| 查詢分類清單（需 scope：categories:read） | `GET /api/v1/categories` | categories:read | `getV1Categories` |
| 新增分類（需 scope：categories:write） | `POST /api/v1/categories` | categories:write | `createV1Category` |
| 更新分類（需 scope：categories:write） | `PATCH /api/v1/categories/{id}` | categories:write | `updateV1Category` |
| 刪除分類（需 scope：categories:write） | `DELETE /api/v1/categories/{id}` | categories:write | `deleteV1Category` |
| 查詢發票清單（需 scope：invoices:read） | `GET /api/v1/invoices` | invoices:read | `getV1Invoices` |
| 查詢連線狀態與預設分攤方式（需 scope：invoices:read） | `GET /api/v1/invoices/settings` | invoices:read | 僅 API |
| 設定發票存摺連線及預設分攤方式（需 scope：invoices:settings:write） | `PUT /api/v1/invoices/settings` | invoices:settings:write | 僅 API |
| 解除發票存摺連線（需 scope：invoices:settings:write） | `DELETE /api/v1/invoices/settings` | invoices:settings:write | 僅 API |
| 匯入一個發票期別（需 scope：invoices:sync） | `POST /api/v1/invoices/sync` | invoices:sync | `syncV1Invoices` |
| 查詢發票與品項明細（需 scope：invoices:read） | `GET /api/v1/invoices/{id}` | invoices:read | `getV1Invoice` |
| 更新發票綁定、不處理狀態、品項分類或分攤（需 scope：invoices:write） | `PATCH /api/v1/invoices/{id}` | invoices:write | `patchV1Invoice` |
| 查詢可綁定的新台幣支出（須同時具備 invoices:read 和 transactions:read） | `GET /api/v1/invoices/{id}/candidates` | invoices:read、transactions:read | `getV1InvoiceCandidates` |
| 信用卡還款（輸入單一總金額，系統依欠款等比例分配到各張卡） | `POST /api/v1/ledger/accounts/credit-card-repayment` | activity:write、accounts:read、transactions:write | `ledgerCreditCardRepayment` |
| 匯出帳戶（CSV／XLSX） | `GET /api/v1/ledger/accounts/export` | exports:read、accounts:read | 僅 API |
| 匯入帳戶 | `POST /api/v1/ledger/accounts/import` | batch:write、accounts:write | `ledgerCreateAccountsImport` |
| 查詢單一帳戶 | `GET /api/v1/ledger/accounts/{id}` | activity:read、accounts:read | `ledgerGetAccountsId` |
| 列出信用卡帳單週期 | `GET /api/v1/ledger/accounts/{id}/cycles` | activity:read、accounts:read | `ledgerGetAccountsIdCycles` |
| 取得帳戶餘額走勢 | `GET /api/v1/ledger/accounts/{id}/history` | activity:read、accounts:read | `ledgerGetAccountHistory` |
| 取得以此帳戶為付款來源時本次納入還款的信用卡欠款快照 | `GET /api/v1/ledger/accounts/{id}/repayment-cards` | activity:read、accounts:read | `ledgerGetRepaymentCards` |
| 取得預算清單（含月份使用量） | `GET /api/v1/ledger/budgets` | planning:read、transactions:read | `ledgerGetBudgets` |
| 新增預算 | `POST /api/v1/ledger/budgets` | planning:write | `ledgerCreateBudget` |
| 刪除預算 | `DELETE /api/v1/ledger/budgets/{id}` | planning:write | `ledgerDeleteBudget` |
| 查詢單一預算 | `GET /api/v1/ledger/budgets/{id}` | planning:read | `ledgerGetBudgetsId` |
| 更新單一預算 | `PUT /api/v1/ledger/budgets/{id}` | planning:write | `ledgerUpdateBudgetsId` |
| 查詢行事曆彙總 | `GET /api/v1/ledger/calendar` | reports:read、planning:read、transactions:read、investments:read | `ledgerGetCalendar` |
| 匯出分類（CSV／XLSX） | `GET /api/v1/ledger/categories/export` | exports:read、categories:read | 僅 API |
| 匯入分類 | `POST /api/v1/ledger/categories/import` | batch:write、categories:write | `ledgerCreateCategoriesImport` |
| 調整分類排序 | `POST /api/v1/ledger/categories/reorder` | activity:write、categories:write | `ledgerCreateCategoriesReorder` |
| 還原預設分類 | `POST /api/v1/ledger/categories/restore-defaults` | batch:write、categories:write | `ledgerCreateCategoriesRestoreDefaults` |
| 查詢單一分類 | `GET /api/v1/ledger/categories/{id}` | activity:read、categories:read | `ledgerGetCategoriesId` |
| 取得某次信用卡還款的分配摘要（含「已與現況不符」判定） | `GET /api/v1/ledger/credit-card-repayment-summaries/{id}` | activity:read、accounts:read | `ledgerGetCreditCardRepaymentSummary` |
| 取得儀表板資料 | `GET /api/v1/ledger/dashboard` | reports:read、planning:read、accounts:read、transactions:read、investments:read、invoices:read | `ledgerGetDashboard` |
| 取得所選帳本的匯率清單與設定 | `GET /api/v1/ledger/exchange-rates` | rates:read | `ledgerGetExchangeRates` |
| 取代所選帳本全部外幣匯率 | `PUT /api/v1/ledger/exchange-rates` | batch:write、rates:write、rates:read | `ledgerSetExchangeRates` |
| 同步所選帳本的匯率 | `POST /api/v1/ledger/exchange-rates/refresh` | batch:write、rates:write、rates:read | `ledgerRefreshExchangeRates` |
| 更新匯率自動更新設定 | `PUT /api/v1/ledger/exchange-rates/settings` | rates:write | `ledgerUpdateExchangeRateSettings` |
| 刪除單一幣別匯率 | `DELETE /api/v1/ledger/exchange-rates/{currency}` | rates:write | `ledgerDeleteExchangeRatesCurrency` |
| 查詢單一幣別匯率 | `GET /api/v1/ledger/exchange-rates/{currency}` | rates:read | `ledgerGetExchangeRatesCurrency` |
| 更新單一幣別匯率 | `PUT /api/v1/ledger/exchange-rates/{currency}` | rates:write | `ledgerUpdateExchangeRatesCurrency` |
| 取得儲蓄目標清單（含進度與預估達成日） | `GET /api/v1/ledger/goals` | planning:read、accounts:read、transactions:read | `ledgerGetSavingsGoals` |
| 新增儲蓄目標 | `POST /api/v1/ledger/goals` | planning:write、accounts:read、transactions:read | `ledgerCreateSavingsGoal` |
| 刪除儲蓄目標 | `DELETE /api/v1/ledger/goals/{id}` | planning:write | `ledgerDeleteSavingsGoal` |
| 取得單一儲蓄目標（含進度） | `GET /api/v1/ledger/goals/{id}` | planning:read、accounts:read、transactions:read | `ledgerGetSavingsGoal` |
| 更新儲蓄目標（不變更起算日） | `PUT /api/v1/ledger/goals/{id}` | planning:write、accounts:read、transactions:read | `ledgerUpdateSavingsGoal` |
| 取得首頁資料 | `GET /api/v1/ledger/home` | reports:read、planning:read、transactions:read、accounts:read、investments:read、invoices:read | `ledgerGetHome` |
| 列出匯入進度 | `GET /api/v1/ledger/imports/progress` | activity:read | `ledgerGetImportsProgress` |
| 取得總資產走勢 | `GET /api/v1/ledger/net-worth` | reports:read、accounts:read、investments:read | `ledgerGetNetWorth` |
| 匯入對帳單並執行比對 | `POST /api/v1/ledger/reconciliation/import` | reconciliation:write、transactions:read | `ledgerCreateReconciliationImport` |
| 刪除對帳匯入設定檔 | `DELETE /api/v1/ledger/reconciliation/profiles` | reconciliation:write | `ledgerDeleteReconciliationProfiles` |
| 列出對帳匯入設定檔 | `GET /api/v1/ledger/reconciliation/profiles` | reconciliation:read | `ledgerGetReconciliationProfiles` |
| 儲存對帳匯入設定檔 | `POST /api/v1/ledger/reconciliation/profiles` | reconciliation:write | `ledgerCreateReconciliationProfiles` |
| 列出對帳工作階段 | `GET /api/v1/ledger/reconciliation/sessions` | reconciliation:read | `ledgerGetReconciliationSessions` |
| 查詢單一對帳工作階段 | `GET /api/v1/ledger/reconciliation/sessions/{sessionId}` | reconciliation:read | `ledgerGetReconciliationSessionsSessionid` |
| 取得固定收支清單 | `GET /api/v1/ledger/recurring` | planning:read、transactions:read | `ledgerGetRecurring` |
| 新增固定收支 | `POST /api/v1/ledger/recurring` | recurring:write、transactions:write | `ledgerCreateRecurring` |
| 手動執行固定收支（產生到期交易） | `POST /api/v1/ledger/recurring/process` | recurring:write、batch:write、transactions:write | `ledgerProcessRecurring` |
| 掃描交易找出疑似週期性群組（僅提示，需使用者確認才建立固定收支） | `GET /api/v1/ledger/recurring/suggestions` | activity:read、transactions:read | `ledgerGetRecurringSuggestions` |
| 忽略某組週期性建議（僅影響提示，不改動任何交易或固定收支） | `POST /api/v1/ledger/recurring/suggestions/dismiss` | recurring:write | `ledgerDismissRecurringSuggestion` |
| 刪除固定收支 | `DELETE /api/v1/ledger/recurring/{id}` | recurring:write、transactions:write | `ledgerDeleteRecurring` |
| 更新固定收支 | `PUT /api/v1/ledger/recurring/{id}` | recurring:write、transactions:write | `ledgerUpdateRecurring` |
| 啟用 / 停用固定收支 | `PATCH /api/v1/ledger/recurring/{id}/toggle` | recurring:write、transactions:write | `ledgerToggleRecurring` |
| 取得還款計畫清單（摘要，不含完整攤還表） | `GET /api/v1/ledger/repayment-plans` | planning:read | `ledgerGetRepaymentPlans` |
| 新增還款計畫 | `POST /api/v1/ledger/repayment-plans` | planning:write | `ledgerCreateRepaymentPlan` |
| 刪除還款計畫 | `DELETE /api/v1/ledger/repayment-plans/{id}` | planning:write | `ledgerDeleteRepaymentPlan` |
| 取得單一還款計畫（含完整攤還表） | `GET /api/v1/ledger/repayment-plans/{id}` | planning:read | `ledgerGetRepaymentPlan` |
| 更新還款計畫並重算攤還表 | `PUT /api/v1/ledger/repayment-plans/{id}` | planning:write | `ledgerUpdateRepaymentPlan` |
| 取得統計報表 | `GET /api/v1/ledger/reports` | reports:read、transactions:read、investments:read、accounts:read | `ledgerGetReports` |
| 匯出統計報表 CSV | `GET /api/v1/ledger/reports/export` | exports:read、transactions:read、reports:read | 僅 API |
| 取得股利紀錄 | `GET /api/v1/ledger/stock-dividends` | investments:read | `ledgerGetStockDividends` |
| 新增股利紀錄 | `POST /api/v1/ledger/stock-dividends` | investments:write | `ledgerCreateStockDividend` |
| 批次刪除股利紀錄 | `POST /api/v1/ledger/stock-dividends/batch-delete` | batch:write、investments:write | `ledgerBatchDeleteStockDividends` |
| 匯出股利（CSV／XLSX） | `GET /api/v1/ledger/stock-dividends/export` | exports:read、investments:read | 僅 API |
| 匯入股利紀錄 | `POST /api/v1/ledger/stock-dividends/import` | batch:write、investments:write | `ledgerImportStockDividends` |
| 從證交所與 Yahoo 同步股利紀錄 | `POST /api/v1/ledger/stock-dividends/sync` | investments:write、investments:read、batch:write | `ledgerSyncStockDividends` |
| 刪除股利紀錄 | `DELETE /api/v1/ledger/stock-dividends/{id}` | investments:write | `ledgerDeleteStockDividend` |
| 更新股利紀錄 | `PUT /api/v1/ledger/stock-dividends/{id}` | investments:write | `ledgerUpdateStockDividend` |
| 查詢股票績效 | `GET /api/v1/ledger/stock-performance` | investments:read（CSV、XLSX 另需 exports:read） | `ledgerGetStockPerformance` |
| 依先進先出計算個別賣出的已實現損益 | `GET /api/v1/ledger/stock-realized` | investments:read | `ledgerGetStockRealized` |
| 查詢股票已實現損益 | `GET /api/v1/ledger/stock-realized-pl` | investments:read | `ledgerGetStockRealizedPl` |
| 取得定期定額清單 | `GET /api/v1/ledger/stock-recurring` | investments:read | `ledgerGetStockRecurring` |
| 新增定期定額 | `POST /api/v1/ledger/stock-recurring` | investments:write | `ledgerCreateStockRecurring` |
| 手動執行定期定額 | `POST /api/v1/ledger/stock-recurring/process` | investments:write、batch:write | `ledgerProcessStockRecurring` |
| 刪除定期定額 | `DELETE /api/v1/ledger/stock-recurring/{id}` | investments:write | `ledgerDeleteStockRecurring` |
| 更新定期定額 | `PUT /api/v1/ledger/stock-recurring/{id}` | investments:write | `ledgerUpdateStockRecurring` |
| 啟用 / 停用定期定額 | `PATCH /api/v1/ledger/stock-recurring/{id}/toggle` | investments:write | `ledgerToggleStockRecurring` |
| 取得股票手續費 / 稅率設定 | `GET /api/v1/ledger/stock-settings` | investments:read | `ledgerGetStockSettings` |
| 更新股票手續費 / 稅率設定 | `PUT /api/v1/ledger/stock-settings` | investments:write | `ledgerUpdateStockSettings` |
| 取得股票交易紀錄（支援篩選分頁） | `GET /api/v1/ledger/stock-transactions` | investments:read | `ledgerGetStockTransactions` |
| 新增股票買賣交易 | `POST /api/v1/ledger/stock-transactions` | investments:write | `ledgerCreateStockTransaction` |
| 批次刪除股票交易 | `POST /api/v1/ledger/stock-transactions/batch-delete` | batch:write、investments:write | `ledgerBatchDeleteStockTransactions` |
| 匯出股票交易（CSV／XLSX） | `GET /api/v1/ledger/stock-transactions/export` | exports:read、investments:read | 僅 API |
| 匯入股票交易紀錄 | `POST /api/v1/ledger/stock-transactions/import` | batch:write、investments:write | `ledgerImportStockTransactions` |
| 刪除股票交易 | `DELETE /api/v1/ledger/stock-transactions/{id}` | investments:write | `ledgerDeleteStockTransaction` |
| 更新股票交易 | `PUT /api/v1/ledger/stock-transactions/{id}` | investments:write | `ledgerUpdateStockTransaction` |
| 取得持股清單（含損益） | `GET /api/v1/ledger/stocks` | investments:read | `ledgerGetStocks` |
| 新增股票 | `POST /api/v1/ledger/stocks` | investments:write | `ledgerCreateStock` |
| 批次查詢股票報價 | `POST /api/v1/ledger/stocks/batch-fetch` | batch:write、investments:read | `ledgerCreateStocksBatchFetch` |
| 批次更新股票現價或下市狀態 | `POST /api/v1/ledger/stocks/batch-price` | batch:write、investments:write | `ledgerBatchUpdateStockPrice` |
| 清除無交易、無股利且無啟用中定期定額的股票 | `POST /api/v1/ledger/stocks/cleanup` | investments:write、batch:write | `ledgerCleanupStocks` |
| 查詢股票即時報價 | `GET /api/v1/ledger/stocks/quote` | investments:read | `ledgerGetStocksQuote` |
| 刪除股票 | `DELETE /api/v1/ledger/stocks/{id}` | investments:write、batch:write | `ledgerDeleteStock` |
| 更新股票基本資料 | `PUT /api/v1/ledger/stocks/{id}` | investments:write | `ledgerUpdateStock` |
| 取得台股歷史日 K 線與所選帳本的交易點位 | `GET /api/v1/ledger/stocks/{id}/history` | investments:read | `ledgerGetStockPriceHistory` |
| 列出標籤統計 | `GET /api/v1/ledger/tags/stats` | activity:read、transactions:read | `ledgerGetTagsStats` |
| 取得交易記錄（支援篩選分頁） | `GET /api/v1/ledger/transactions` | activity:read、transactions:read、invoices:read | `ledgerGetTransactions` |
| 新增交易 | `POST /api/v1/ledger/transactions` | activity:write、transactions:write | `ledgerCreateTransaction` |
| 查詢交易附件儲存用量 | `GET /api/v1/ledger/transactions/attachments/storage` | attachments:read | `ledgerGetTransactionsAttachmentsStorage` |
| 批次刪除交易 | `POST /api/v1/ledger/transactions/batch-delete` | batch:write、transactions:write、activity:write | `ledgerBatchDeleteTransactions` |
| 批次增刪交易標籤 | `POST /api/v1/ledger/transactions/batch-tags` | batch:write、transactions:write | `ledgerCreateTransactionsBatchTags` |
| 批次更新交易（分類 / 帳戶 / 日期） | `POST /api/v1/ledger/transactions/batch-update` | batch:write、transactions:write、activity:write | `ledgerBatchUpdateTransactions` |
| 匯出交易（CSV／XLSX） | `GET /api/v1/ledger/transactions/export` | exports:read、transactions:read、activity:read | 僅 API |
| CSV 匯入交易記錄 | `POST /api/v1/ledger/transactions/import` | batch:write、transactions:write、accounts:write、categories:write、activity:write | `ledgerImportTransactions` |
| 收據影像辨識（草稿預填，不寫入資料庫） | `POST /api/v1/ledger/transactions/receipt-ocr` | receipts:recognize、attachments:read | 僅 API |
| 依摘要與歷史紀錄取得分類建議（Top-N 附信心度；僅提示，需使用者確認才寫入） | `GET /api/v1/ledger/transactions/suggestions` | activity:read、transactions:read、categories:read | `ledgerGetTransactionCategorySuggestions` |
| 帳戶間轉帳 | `POST /api/v1/ledger/transactions/transfer` | activity:write、transactions:write | `ledgerCreateTransfer` |
| 刪除單筆交易 | `DELETE /api/v1/ledger/transactions/{txId}` | activity:write、transactions:write | `ledgerDeleteTransaction` |
| 查詢單一交易 | `GET /api/v1/ledger/transactions/{txId}` | activity:read、transactions:read、attachments:read、invoices:read | `ledgerGetTransactionsTxid` |
| 更新交易 | `PUT /api/v1/ledger/transactions/{txId}` | activity:write、transactions:write | `ledgerUpdateTransaction` |
| 列出交易附件 | `GET /api/v1/ledger/transactions/{txId}/attachments` | attachments:read | `ledgerGetTransactionsTxidAttachments` |
| 上傳交易附件照片（最多 5 張） | `POST /api/v1/ledger/transactions/{txId}/attachments` | attachments:write | 僅 API |
| 刪除指定交易附件 | `DELETE /api/v1/ledger/transactions/{txId}/attachments/{attachmentId}` | attachments:write | `ledgerDeleteTransactionsTxidAttachmentsAttachmentid` |
| 下載交易附件檔案 | `GET /api/v1/ledger/transactions/{txId}/attachments/{attachmentId}/file` | attachments:read | 僅 API |
| 還原（移除）一筆由 AI 透過 MCP 建立的交易 | `POST /api/v1/ledger/transactions/{txId}/restore-ai-created` | activity:write、transactions:write | `ledgerRestoreAiCreatedTransaction` |
| 預覽「備註經 AI 修改」還原後的內容（唯讀） | `GET /api/v1/ledger/transactions/{txId}/restore-ai-note` | activity:read、transactions:read | `ledgerPreviewAiNoteRestore` |
| 確認執行備註還原 | `POST /api/v1/ledger/transactions/{txId}/restore-ai-note` | activity:write、transactions:write、transactions:read | `ledgerRestoreAiNote` |
| 查詢可存取帳本清單（任一有效 Token） | `GET /api/v1/ledgers` | 有效 Token | `getV1Ledgers` |
| 查詢 Token 對應使用者（任一有效 Token） | `GET /api/v1/me` | 有效 Token | `getV1Me` |
| 查詢固定收支清單（唯讀，需 scope：transactions:read） | `GET /api/v1/recurring` | transactions:read | `getV1Recurring` |
| 統計摘要（需 scope：transactions:read） | `GET /api/v1/stats/summary` | transactions:read | `getV1StatsSummary` |
| 查詢標籤清單（需 scope：transactions:read） | `GET /api/v1/tags` | transactions:read | `getV1Tags` |
| 新增標籤（需 scope：transactions:write） | `POST /api/v1/tags` | transactions:write | `createV1Tag` |
| 更新標籤（需 scope：transactions:write） | `PATCH /api/v1/tags/{id}` | transactions:write | `updateV1Tag` |
| 刪除標籤（需 scope：transactions:write） | `DELETE /api/v1/tags/{id}` | transactions:write | `deleteV1Tag` |
| 查詢交易清單（需 scope：transactions:read） | `GET /api/v1/transactions` | transactions:read | `getV1Transactions` |
| 新增交易（需 scope：transactions:write） | `POST /api/v1/transactions` | transactions:write | `createV1Transaction` |
| 批次查詢補匯交易分類（需 scopes：transactions:read、categories:read） | `POST /api/v1/transactions/category-suggestions` | transactions:read、categories:read | `getV1BankBackfillCategorySuggestions` |
| 查詢單筆交易（需 scope：transactions:read） | `GET /api/v1/transactions/{id}` | transactions:read | `getV1Transaction` |
| 更新單筆交易（需 scope：transactions:write） | `PATCH /api/v1/transactions/{id}` | transactions:write | `updateV1Transaction` |
| 刪除單筆交易（需 scope：transactions:write） | `DELETE /api/v1/transactions/{id}` | transactions:write | `deleteV1Transaction` |
| 更新既有交易的分類（需 scope：transactions:write） | `PATCH /api/v1/transactions/{id}/category` | transactions:write | `updateV1ExpenseCategory` |
| 查詢 Webhook 訂閱清單（需 scope：webhooks:manage） | `GET /api/v1/webhooks` | webhooks:manage | 僅 API |
| 新增 Webhook 訂閱（需 scope：webhooks:manage） | `POST /api/v1/webhooks` | webhooks:manage | 僅 API |
| 查詢 Webhook 投遞紀錄（需 scope：webhooks:manage） | `GET /api/v1/webhooks/deliveries` | webhooks:manage | 僅 API |
| 更新 Webhook 訂閱（需 scope：webhooks:manage） | `PATCH /api/v1/webhooks/{id}` | webhooks:manage | 僅 API |
| 刪除 Webhook 訂閱（需 scope：webhooks:manage） | `DELETE /api/v1/webhooks/{id}` | webhooks:manage | 僅 API |

## 從網頁操作找 API

依伺服器帳本資料路徑規則列出 137 個網頁操作。表內列出相對應的功能，請按右側 API 的參數和回應格式串接。
同一項功能可能有舊版 App 相容路徑。登入、個人偏好、成員管理及後台等其他路徑未納入這個數字。

| 網頁請求 | API Token 請求 | 本機 MCP |
|---|---|---|
| `GET /api/accounts` | `GET /api/v1/accounts` | `getV1Accounts` |
| `POST /api/accounts` | `POST /api/v1/accounts` | `createV1Account` |
| `POST /api/accounts/credit-card-repayment` | `POST /api/v1/ledger/accounts/credit-card-repayment` | `ledgerCreditCardRepayment` |
| `GET /api/accounts/export` | `GET /api/v1/ledger/accounts/export` | 僅 API |
| `POST /api/accounts/import` | `POST /api/v1/ledger/accounts/import` | `ledgerCreateAccountsImport` |
| `PUT /api/accounts/{id}` | `PATCH /api/v1/accounts/{id}` | `updateV1Account` |
| `DELETE /api/accounts/{id}` | `DELETE /api/v1/accounts/{id}` | `deleteV1Account` |
| `GET /api/accounts/{id}` | `GET /api/v1/ledger/accounts/{id}` | `ledgerGetAccountsId` |
| `PATCH /api/accounts/{id}` | `PATCH /api/v1/accounts/{id}` | `updateV1Account` |
| `GET /api/accounts/{id}/cycles` | `GET /api/v1/ledger/accounts/{id}/cycles` | `ledgerGetAccountsIdCycles` |
| `GET /api/accounts/{id}/history` | `GET /api/v1/ledger/accounts/{id}/history` | `ledgerGetAccountHistory` |
| `GET /api/accounts/{id}/repayment-cards` | `GET /api/v1/ledger/accounts/{id}/repayment-cards` | `ledgerGetRepaymentCards` |
| `GET /api/budgets` | `GET /api/v1/ledger/budgets` | `ledgerGetBudgets` |
| `POST /api/budgets` | `POST /api/v1/ledger/budgets` | `ledgerCreateBudget` |
| `DELETE /api/budgets/{id}` | `DELETE /api/v1/ledger/budgets/{id}` | `ledgerDeleteBudget` |
| `GET /api/budgets/{id}` | `GET /api/v1/ledger/budgets/{id}` | `ledgerGetBudgetsId` |
| `PUT /api/budgets/{id}` | `PUT /api/v1/ledger/budgets/{id}` | `ledgerUpdateBudgetsId` |
| `GET /api/calendar` | `GET /api/v1/ledger/calendar` | `ledgerGetCalendar` |
| `GET /api/categories` | `GET /api/v1/categories` | `getV1Categories` |
| `POST /api/categories` | `POST /api/v1/categories` | `createV1Category` |
| `GET /api/categories/export` | `GET /api/v1/ledger/categories/export` | 僅 API |
| `POST /api/categories/import` | `POST /api/v1/ledger/categories/import` | `ledgerCreateCategoriesImport` |
| `POST /api/categories/reorder` | `POST /api/v1/ledger/categories/reorder` | `ledgerCreateCategoriesReorder` |
| `POST /api/categories/restore-defaults` | `POST /api/v1/ledger/categories/restore-defaults` | `ledgerCreateCategoriesRestoreDefaults` |
| `PUT /api/categories/{id}` | `PATCH /api/v1/categories/{id}` | `updateV1Category` |
| `DELETE /api/categories/{id}` | `DELETE /api/v1/categories/{id}` | `deleteV1Category` |
| `GET /api/categories/{id}` | `GET /api/v1/ledger/categories/{id}` | `ledgerGetCategoriesId` |
| `GET /api/credit-card-repayment-summaries/{id}` | `GET /api/v1/ledger/credit-card-repayment-summaries/{id}` | `ledgerGetCreditCardRepaymentSummary` |
| `GET /api/dashboard` | `GET /api/v1/ledger/dashboard` | `ledgerGetDashboard` |
| `GET /api/exchange-rates` | `GET /api/v1/ledger/exchange-rates` | `ledgerGetExchangeRates` |
| `PUT /api/exchange-rates` | `PUT /api/v1/ledger/exchange-rates` | `ledgerSetExchangeRates` |
| `POST /api/exchange-rates/refresh` | `POST /api/v1/ledger/exchange-rates/refresh` | `ledgerRefreshExchangeRates` |
| `PUT /api/exchange-rates/settings` | `PUT /api/v1/ledger/exchange-rates/settings` | `ledgerUpdateExchangeRateSettings` |
| `DELETE /api/exchange-rates/{currency}` | `DELETE /api/v1/ledger/exchange-rates/{currency}` | `ledgerDeleteExchangeRatesCurrency` |
| `GET /api/exchange-rates/{currency}` | `GET /api/v1/ledger/exchange-rates/{currency}` | `ledgerGetExchangeRatesCurrency` |
| `PUT /api/exchange-rates/{currency}` | `PUT /api/v1/ledger/exchange-rates/{currency}` | `ledgerUpdateExchangeRatesCurrency` |
| `GET /api/goals` | `GET /api/v1/ledger/goals` | `ledgerGetSavingsGoals` |
| `POST /api/goals` | `POST /api/v1/ledger/goals` | `ledgerCreateSavingsGoal` |
| `GET /api/goals/{id}` | `GET /api/v1/ledger/goals/{id}` | `ledgerGetSavingsGoal` |
| `PUT /api/goals/{id}` | `PUT /api/v1/ledger/goals/{id}` | `ledgerUpdateSavingsGoal` |
| `DELETE /api/goals/{id}` | `DELETE /api/v1/ledger/goals/{id}` | `ledgerDeleteSavingsGoal` |
| `GET /api/home` | `GET /api/v1/ledger/home` | `ledgerGetHome` |
| `GET /api/imports/progress` | `GET /api/v1/ledger/imports/progress` | `ledgerGetImportsProgress` |
| `GET /api/invoices` | `GET /api/v1/invoices` | `getV1Invoices` |
| `GET /api/invoices/settings` | `GET /api/v1/invoices/settings` | 僅 API |
| `PUT /api/invoices/settings` | `PUT /api/v1/invoices/settings` | 僅 API |
| `DELETE /api/invoices/settings` | `DELETE /api/v1/invoices/settings` | 僅 API |
| `POST /api/invoices/sync` | `POST /api/v1/invoices/sync` | `syncV1Invoices` |
| `GET /api/invoices/{id}` | `GET /api/v1/invoices/{id}` | `getV1Invoice` |
| `PATCH /api/invoices/{id}` | `PATCH /api/v1/invoices/{id}` | `patchV1Invoice` |
| `GET /api/invoices/{id}/candidates` | `GET /api/v1/invoices/{id}/candidates` | `getV1InvoiceCandidates` |
| `GET /api/net-worth` | `GET /api/v1/ledger/net-worth` | `ledgerGetNetWorth` |
| `POST /api/reconciliation/import` | `POST /api/v1/ledger/reconciliation/import` | `ledgerCreateReconciliationImport` |
| `DELETE /api/reconciliation/profiles` | `DELETE /api/v1/ledger/reconciliation/profiles` | `ledgerDeleteReconciliationProfiles` |
| `GET /api/reconciliation/profiles` | `GET /api/v1/ledger/reconciliation/profiles` | `ledgerGetReconciliationProfiles` |
| `POST /api/reconciliation/profiles` | `POST /api/v1/ledger/reconciliation/profiles` | `ledgerCreateReconciliationProfiles` |
| `GET /api/reconciliation/sessions` | `GET /api/v1/ledger/reconciliation/sessions` | `ledgerGetReconciliationSessions` |
| `GET /api/reconciliation/sessions/{sessionId}` | `GET /api/v1/ledger/reconciliation/sessions/{sessionId}` | `ledgerGetReconciliationSessionsSessionid` |
| `GET /api/recurring` | `GET /api/v1/ledger/recurring` | `ledgerGetRecurring` |
| `POST /api/recurring` | `POST /api/v1/ledger/recurring` | `ledgerCreateRecurring` |
| `POST /api/recurring/process` | `POST /api/v1/ledger/recurring/process` | `ledgerProcessRecurring` |
| `GET /api/recurring/suggestions` | `GET /api/v1/ledger/recurring/suggestions` | `ledgerGetRecurringSuggestions` |
| `POST /api/recurring/suggestions/dismiss` | `POST /api/v1/ledger/recurring/suggestions/dismiss` | `ledgerDismissRecurringSuggestion` |
| `PUT /api/recurring/{id}` | `PUT /api/v1/ledger/recurring/{id}` | `ledgerUpdateRecurring` |
| `DELETE /api/recurring/{id}` | `DELETE /api/v1/ledger/recurring/{id}` | `ledgerDeleteRecurring` |
| `PATCH /api/recurring/{id}/toggle` | `PATCH /api/v1/ledger/recurring/{id}/toggle` | `ledgerToggleRecurring` |
| `POST /api/recurring/{id}/toggle` | `PATCH /api/v1/ledger/recurring/{id}/toggle` | `ledgerToggleRecurring` |
| `GET /api/repayment-plans` | `GET /api/v1/ledger/repayment-plans` | `ledgerGetRepaymentPlans` |
| `POST /api/repayment-plans` | `POST /api/v1/ledger/repayment-plans` | `ledgerCreateRepaymentPlan` |
| `GET /api/repayment-plans/{id}` | `GET /api/v1/ledger/repayment-plans/{id}` | `ledgerGetRepaymentPlan` |
| `PUT /api/repayment-plans/{id}` | `PUT /api/v1/ledger/repayment-plans/{id}` | `ledgerUpdateRepaymentPlan` |
| `DELETE /api/repayment-plans/{id}` | `DELETE /api/v1/ledger/repayment-plans/{id}` | `ledgerDeleteRepaymentPlan` |
| `GET /api/reports` | `GET /api/v1/ledger/reports` | `ledgerGetReports` |
| `GET /api/reports/export` | `GET /api/v1/ledger/reports/export` | 僅 API |
| `GET /api/stock-dividends` | `GET /api/v1/ledger/stock-dividends` | `ledgerGetStockDividends` |
| `POST /api/stock-dividends` | `POST /api/v1/ledger/stock-dividends` | `ledgerCreateStockDividend` |
| `POST /api/stock-dividends/batch-delete` | `POST /api/v1/ledger/stock-dividends/batch-delete` | `ledgerBatchDeleteStockDividends` |
| `GET /api/stock-dividends/export` | `GET /api/v1/ledger/stock-dividends/export` | 僅 API |
| `POST /api/stock-dividends/import` | `POST /api/v1/ledger/stock-dividends/import` | `ledgerImportStockDividends` |
| `POST /api/stock-dividends/sync` | `POST /api/v1/ledger/stock-dividends/sync` | `ledgerSyncStockDividends` |
| `PUT /api/stock-dividends/{id}` | `PUT /api/v1/ledger/stock-dividends/{id}` | `ledgerUpdateStockDividend` |
| `DELETE /api/stock-dividends/{id}` | `DELETE /api/v1/ledger/stock-dividends/{id}` | `ledgerDeleteStockDividend` |
| `GET /api/stock-performance` | `GET /api/v1/ledger/stock-performance` | `ledgerGetStockPerformance` |
| `GET /api/stock-realized` | `GET /api/v1/ledger/stock-realized` | `ledgerGetStockRealized` |
| `GET /api/stock-realized-pl` | `GET /api/v1/ledger/stock-realized-pl` | `ledgerGetStockRealizedPl` |
| `GET /api/stock-recurring` | `GET /api/v1/ledger/stock-recurring` | `ledgerGetStockRecurring` |
| `POST /api/stock-recurring` | `POST /api/v1/ledger/stock-recurring` | `ledgerCreateStockRecurring` |
| `POST /api/stock-recurring/process` | `POST /api/v1/ledger/stock-recurring/process` | `ledgerProcessStockRecurring` |
| `PUT /api/stock-recurring/{id}` | `PUT /api/v1/ledger/stock-recurring/{id}` | `ledgerUpdateStockRecurring` |
| `DELETE /api/stock-recurring/{id}` | `DELETE /api/v1/ledger/stock-recurring/{id}` | `ledgerDeleteStockRecurring` |
| `PATCH /api/stock-recurring/{id}/toggle` | `PATCH /api/v1/ledger/stock-recurring/{id}/toggle` | `ledgerToggleStockRecurring` |
| `GET /api/stock-settings` | `GET /api/v1/ledger/stock-settings` | `ledgerGetStockSettings` |
| `PUT /api/stock-settings` | `PUT /api/v1/ledger/stock-settings` | `ledgerUpdateStockSettings` |
| `GET /api/stock-transactions` | `GET /api/v1/ledger/stock-transactions` | `ledgerGetStockTransactions` |
| `POST /api/stock-transactions` | `POST /api/v1/ledger/stock-transactions` | `ledgerCreateStockTransaction` |
| `POST /api/stock-transactions/batch-delete` | `POST /api/v1/ledger/stock-transactions/batch-delete` | `ledgerBatchDeleteStockTransactions` |
| `GET /api/stock-transactions/export` | `GET /api/v1/ledger/stock-transactions/export` | 僅 API |
| `POST /api/stock-transactions/import` | `POST /api/v1/ledger/stock-transactions/import` | `ledgerImportStockTransactions` |
| `PUT /api/stock-transactions/{id}` | `PUT /api/v1/ledger/stock-transactions/{id}` | `ledgerUpdateStockTransaction` |
| `DELETE /api/stock-transactions/{id}` | `DELETE /api/v1/ledger/stock-transactions/{id}` | `ledgerDeleteStockTransaction` |
| `GET /api/stocks` | `GET /api/v1/ledger/stocks` | `ledgerGetStocks` |
| `POST /api/stocks` | `POST /api/v1/ledger/stocks` | `ledgerCreateStock` |
| `POST /api/stocks/batch-fetch` | `POST /api/v1/ledger/stocks/batch-fetch` | `ledgerCreateStocksBatchFetch` |
| `POST /api/stocks/batch-price` | `POST /api/v1/ledger/stocks/batch-price` | `ledgerBatchUpdateStockPrice` |
| `POST /api/stocks/cleanup` | `POST /api/v1/ledger/stocks/cleanup` | `ledgerCleanupStocks` |
| `GET /api/stocks/quote` | `GET /api/v1/ledger/stocks/quote` | `ledgerGetStocksQuote` |
| `PUT /api/stocks/{id}` | `PUT /api/v1/ledger/stocks/{id}` | `ledgerUpdateStock` |
| `DELETE /api/stocks/{id}` | `DELETE /api/v1/ledger/stocks/{id}` | `ledgerDeleteStock` |
| `GET /api/stocks/{id}/history` | `GET /api/v1/ledger/stocks/{id}/history` | `ledgerGetStockPriceHistory` |
| `GET /api/tags` | `GET /api/v1/tags` | `getV1Tags` |
| `POST /api/tags` | `POST /api/v1/tags` | `createV1Tag` |
| `GET /api/tags/stats` | `GET /api/v1/ledger/tags/stats` | `ledgerGetTagsStats` |
| `DELETE /api/tags/{id}` | `DELETE /api/v1/tags/{id}` | `deleteV1Tag` |
| `PATCH /api/tags/{id}` | `PATCH /api/v1/tags/{id}` | `updateV1Tag` |
| `PUT /api/tags/{id}` | `PATCH /api/v1/tags/{id}` | `updateV1Tag` |
| `GET /api/transactions` | `GET /api/v1/ledger/transactions` | `ledgerGetTransactions` |
| `POST /api/transactions` | `POST /api/v1/ledger/transactions` | `ledgerCreateTransaction` |
| `GET /api/transactions/attachments/storage` | `GET /api/v1/ledger/transactions/attachments/storage` | `ledgerGetTransactionsAttachmentsStorage` |
| `POST /api/transactions/batch-delete` | `POST /api/v1/ledger/transactions/batch-delete` | `ledgerBatchDeleteTransactions` |
| `POST /api/transactions/batch-tags` | `POST /api/v1/ledger/transactions/batch-tags` | `ledgerCreateTransactionsBatchTags` |
| `POST /api/transactions/batch-update` | `POST /api/v1/ledger/transactions/batch-update` | `ledgerBatchUpdateTransactions` |
| `GET /api/transactions/export` | `GET /api/v1/ledger/transactions/export` | 僅 API |
| `POST /api/transactions/import` | `POST /api/v1/ledger/transactions/import` | `ledgerImportTransactions` |
| `POST /api/transactions/receipt-ocr` | `POST /api/v1/ledger/transactions/receipt-ocr` | 僅 API |
| `GET /api/transactions/suggestions` | `GET /api/v1/ledger/transactions/suggestions` | `ledgerGetTransactionCategorySuggestions` |
| `POST /api/transactions/transfer` | `POST /api/v1/ledger/transactions/transfer` | `ledgerCreateTransfer` |
| `PUT /api/transactions/{txId}` | `PUT /api/v1/ledger/transactions/{txId}` | `ledgerUpdateTransaction` |
| `DELETE /api/transactions/{txId}` | `DELETE /api/v1/ledger/transactions/{txId}` | `ledgerDeleteTransaction` |
| `GET /api/transactions/{txId}` | `GET /api/v1/ledger/transactions/{txId}` | `ledgerGetTransactionsTxid` |
| `PATCH /api/transactions/{txId}` | `PUT /api/v1/ledger/transactions/{txId}` | `ledgerUpdateTransaction` |
| `GET /api/transactions/{txId}/attachments` | `GET /api/v1/ledger/transactions/{txId}/attachments` | `ledgerGetTransactionsTxidAttachments` |
| `POST /api/transactions/{txId}/attachments` | `POST /api/v1/ledger/transactions/{txId}/attachments` | 僅 API |
| `DELETE /api/transactions/{txId}/attachments/{attachmentId}` | `DELETE /api/v1/ledger/transactions/{txId}/attachments/{attachmentId}` | `ledgerDeleteTransactionsTxidAttachmentsAttachmentid` |
| `GET /api/transactions/{txId}/attachments/{attachmentId}/file` | `GET /api/v1/ledger/transactions/{txId}/attachments/{attachmentId}/file` | 僅 API |
| `POST /api/transactions/{txId}/restore-ai-created` | `POST /api/v1/ledger/transactions/{txId}/restore-ai-created` | `ledgerRestoreAiCreatedTransaction` |
| `GET /api/transactions/{txId}/restore-ai-note` | `GET /api/v1/ledger/transactions/{txId}/restore-ai-note` | `ledgerPreviewAiNoteRestore` |
| `POST /api/transactions/{txId}/restore-ai-note` | `POST /api/v1/ledger/transactions/{txId}/restore-ai-note` | `ledgerRestoreAiNote` |
