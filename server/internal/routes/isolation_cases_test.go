package routes_test

// isoCase 是一個操作的正確用法。<表名-id> 會換成某個人的識別碼。
//
// 對照組用乙自己的登入與識別碼送出，必須成功，才證明這組內容真的走得到讀寫資料的地方。
// 攻擊組用甲的登入，把其中一個或全部識別碼換成乙的。
type isoCase struct {
	path  []string // 依序填入 {…}
	query string
	body  string
}

const (
	isoTx       = `"type":"expense","amount":120,"originalAmount":120,"currency":"TWD","fxRate":1,"date":"2026-12-20","note":"n","excludeFromStats":false`
	isoGoal     = `"name":"g","targetAmount":5000,"targetDate":"2027-12-31"`
	isoPlan     = `"name":"p","principal":12000,"annualRatePercent":2,"periods":12,"startDate":"2026-12-01"`
	isoRec      = `"type":"expense","amount":100,"currency":"TWD","fxRate":1,"fxFee":0,"frequency":"monthly","startDate":"2026-12-31","note":"n"`
	isoTrade    = `"type":"buy","shares":1000,"price":10,"date":"2026-12-20","fee":0,"tax":0,"note":"n"`
	isoDividend = `"date":"2026-12-20","cashDividend":100,"stockDividendShares":0,"note":"n"`
	isoStockRec = `"amount":3000,"frequency":"monthly","startDate":"2026-12-31","note":"n"`
	isoWebhook  = `"url":"https://hooks.example.test/x","events":["transaction.created"]`
)

func isoPath(ids ...string) isoCase { return isoCase{path: ids} }

// isoCases 列出所有帶有識別碼的操作，不論識別碼在網址、查詢參數還是本文。
// 帶有 {…} 卻不在這裡、也不在 isoNoOwner 的操作，測試會直接失敗。
var isoCases = map[string]isoCase{
	"GET /api/accounts/{id}":                                       isoPath("<accounts-id>"),
	"GET /api/accounts/{id}/cycles":                                isoPath("<accounts-card>"),
	"GET /api/accounts/{id}/history":                               isoPath("<accounts-id>"),
	"GET /api/accounts/{id}/repayment-cards":                       isoPath("<accounts-id>"),
	"POST /api/accounts":                                           {body: `{"name":"n","category":"credit_card","currency":"TWD","linkedBankId":"<accounts-id>"}`},
	"PUT /api/accounts/{id}":                                       {path: []string{"<accounts-card>"}, body: `{"name":"n","linkedBankId":"<accounts-id>"}`},
	"PATCH /api/accounts/{id}":                                     {path: []string{"<accounts-card>"}, body: `{"name":"n","linkedBankId":"<accounts-id>"}`},
	"DELETE /api/accounts/{id}":                                    isoPath("<accounts-broker>"),
	"POST /api/accounts/credit-card-repayment":                     {body: `{"fromAccountId":"<accounts-id>","date":"2026-12-20","totalAmount":1}`},
	"GET /api/credit-card-repayment-summaries/{id}":                isoPath("<credit_card_repayment_summaries-id>"),
	"GET /api/repayment-plans/{id}":                                isoPath("<repayment_plans-id>"),
	"POST /api/repayment-plans":                                    {body: `{` + isoPlan + `,"accountId":"<accounts-id>"}`},
	"PUT /api/repayment-plans/{id}":                                {path: []string{"<repayment_plans-id>"}, body: `{` + isoPlan + `,"accountId":"<accounts-id>"}`},
	"DELETE /api/repayment-plans/{id}":                             isoPath("<repayment_plans-id>"),
	"GET /api/budgets/{id}":                                        isoPath("<budgets-id>"),
	"POST /api/budgets":                                            {body: `{"amount":5,"yearMonth":"2026-11","categoryId":"<categories-id>"}`},
	"PUT /api/budgets/{id}":                                        {path: []string{"<budgets-id>"}, body: `{"amount":5,"yearMonth":"2026-12","categoryId":"<categories-id>"}`},
	"DELETE /api/budgets/{id}":                                     isoPath("<budgets-id>"),
	"GET /api/goals/{id}":                                          isoPath("<savings_goals-id>"),
	"POST /api/goals":                                              {body: `{` + isoGoal + `,"accountId":"<accounts-id>"}`},
	"PUT /api/goals/{id}":                                          {path: []string{"<savings_goals-id>"}, body: `{` + isoGoal + `,"accountId":null,"categoryId":"<categories-id>"}`},
	"DELETE /api/goals/{id}":                                       isoPath("<savings_goals-id>"),
	"GET /api/categories/{id}":                                     isoPath("<categories-id>"),
	"POST /api/categories":                                         {body: `{"name":"n","type":"expense","color":"#123456","parentId":"<categories-parent>"}`},
	"PUT /api/categories/{id}":                                     {path: []string{"<categories-id>"}, body: `{"name":"n","type":"expense","color":"#123456","parentId":"<categories-parent>"}`},
	"DELETE /api/categories/{id}":                                  isoPath("<categories-unused>"),
	"POST /api/categories/reorder":                                 {body: `{"scope":"parents:expense","items":[{"id":"<categories-parent>","sortOrder":3}]}`},
	"GET /api/tags/stats":                                          {query: "tagIds=<transaction_tags-id>"},
	"PUT /api/tags/{id}":                                           {path: []string{"<transaction_tags-id>"}, body: `{"name":"n"}`},
	"PATCH /api/tags/{id}":                                         {path: []string{"<transaction_tags-id>"}, body: `{"name":"n"}`},
	"DELETE /api/tags/{id}":                                        isoPath("<transaction_tags-id>"),
	"GET /api/reports/export":                                      {query: "type=expense&from=2026-12-01&to=2026-12-31"},
	"GET /api/transactions":                                        {query: "accountId=<accounts-id>&categoryId=<categories-id>&tagIds=<transaction_tags-id>"},
	"GET /api/transactions/{txId}":                                 isoPath("<transactions-id>"),
	"POST /api/transactions":                                       {body: `{` + isoTx + `,"categoryId":"<categories-id>","accountId":"<accounts-id>","tagIds":["<transaction_tags-id>"]}`},
	"PUT /api/transactions/{txId}":                                 {path: []string{"<transactions-id>"}, body: `{` + isoTx + `,"categoryId":"<categories-id>","accountId":"<accounts-id>","tagIds":["<transaction_tags-id>"]}`},
	"PATCH /api/transactions/{txId}":                               {path: []string{"<transactions-id>"}, body: `{` + isoTx + `,"categoryId":"<categories-id>","accountId":"<accounts-id>","tagIds":["<transaction_tags-id>"]}`},
	"DELETE /api/transactions/{txId}":                              isoPath("<transactions-id>"),
	"POST /api/transactions/transfer":                              {body: `{"fromAccountId":"<accounts-id>","toAccountId":"<accounts-broker>","amount":10,"date":"2026-12-20"}`},
	"POST /api/transfers":                                          {body: `{"fromId":"<accounts-id>","toId":"<accounts-broker>","amount":10,"date":"2026-12-20"}`},
	"POST /api/transactions/batch-delete":                          {body: `{"ids":["<transactions-id>"]}`},
	"POST /api/transactions/batch-update":                          {body: `{"ids":["<transactions-id>"],"fields":{"categoryId":"<categories-id>","accountId":"<accounts-id>"}}`},
	"POST /api/transactions/batch-tags":                            {body: `{"ids":["<transactions-id>"],"tagIds":["<transaction_tags-id>"],"action":"remove"}`},
	"POST /api/transactions/{txId}/restore-ai-created":             isoPath("<transactions-id>"),
	"GET /api/transactions/{txId}/restore-ai-note":                 isoPath("<transactions-id>"),
	"POST /api/transactions/{txId}/restore-ai-note":                {path: []string{"<transactions-id>"}, body: `{"expectedUpdatedAt":1}`},
	"GET /api/transactions/{txId}/attachments":                     isoPath("<transactions-id>"),
	"POST /api/transactions/{txId}/attachments":                    isoPath("<transactions-id>"), // 本文是照片，另外處理
	"DELETE /api/transactions/{txId}/attachments/{attachmentId}":   isoPath("<transactions-id>", "<transaction_attachments-id>"),
	"GET /api/transactions/{txId}/attachments/{attachmentId}/file": isoPath("<transactions-id>", "<transaction_attachments-id>"),
	"POST /api/transactions/receipt-ocr":                           {body: `{"transactionId":"<transactions-id>","attachmentId":"<transaction_attachments-id>"}`},
	"POST /api/recurring":                                          {body: `{` + isoRec + `,"categoryId":"<categories-id>","accountId":"<accounts-id>"}`},
	"PUT /api/recurring/{id}":                                      {path: []string{"<recurring-id>"}, body: `{` + isoRec + `,"categoryId":"<categories-id>","accountId":"<accounts-id>"}`},
	"DELETE /api/recurring/{id}":                                   isoPath("<recurring-id>"),
	"PATCH /api/recurring/{id}/toggle":                             isoPath("<recurring-id>"),
	"POST /api/recurring/{id}/toggle":                              isoPath("<recurring-id>"),
	"PUT /api/stocks/{id}":                                         {path: []string{"<stocks-id>"}, body: `{"name":"n","currentPrice":5,"stockType":"stock"}`},
	"DELETE /api/stocks/{id}":                                      isoPath("<stocks-unused>"),
	"GET /api/stocks/{id}/history":                                 isoPath("<stocks-id>"),
	"POST /api/stocks/batch-fetch":                                 {body: `{"stockIds":["<stocks-id>"]}`},
	"POST /api/stocks/batch-price":                                 {body: `{"updates":[{"stockId":"<stocks-id>","currentPrice":9,"delisted":true}]}`},
	"POST /api/stocks/cleanup":                                     {body: `{"stockIds":["<stocks-unused>"]}`},
	"GET /api/stock-realized":                                      {query: "stockId=<stocks-id>"},
	"GET /api/stock-realized-pl":                                   {query: "stockId=<stocks-id>"},
	"GET /api/stock-transactions":                                  {query: "stockId=<stocks-id>"},
	"POST /api/stock-transactions":                                 {body: `{` + isoTrade + `,"stockId":"<stocks-id>","accountId":"<accounts-broker>"}`},
	"PUT /api/stock-transactions/{id}":                             {path: []string{"<stock_transactions-id>"}, body: `{` + isoTrade + `,"stockId":"<stocks-id>","accountId":"<accounts-broker>"}`},
	"DELETE /api/stock-transactions/{id}":                          isoPath("<stock_transactions-id>"),
	"POST /api/stock-transactions/batch-delete":                    {body: `{"ids":["<stock_transactions-id>"]}`},
	"GET /api/stock-dividends":                                     {query: "stockId=<stocks-id>"},
	"POST /api/stock-dividends":                                    {body: `{` + isoDividend + `,"stockId":"<stocks-id>","accountId":"<accounts-broker>"}`},
	"PUT /api/stock-dividends/{id}":                                {path: []string{"<stock_dividends-id>"}, body: `{` + isoDividend + `,"accountId":"<accounts-broker>"}`},
	"DELETE /api/stock-dividends/{id}":                             isoPath("<stock_dividends-id>"),
	"POST /api/stock-dividends/batch-delete":                       {body: `{"ids":["<stock_dividends-id>"]}`},
	"POST /api/stock-recurring":                                    {body: `{` + isoStockRec + `,"stockId":"<stocks-id>","accountId":"<accounts-broker>"}`},
	"PUT /api/stock-recurring/{id}":                                {path: []string{"<stock_recurring-id>"}, body: `{` + isoStockRec + `,"stockId":"<stocks-id>","accountId":"<accounts-broker>"}`},
	"DELETE /api/stock-recurring/{id}":                             isoPath("<stock_recurring-id>"),
	"PATCH /api/stock-recurring/{id}/toggle":                       isoPath("<stock_recurring-id>"),
	"GET /api/reconciliation/sessions/{sessionId}":                 isoPath("<reconciliation_sessions-id>"),
	"DELETE /api/reconciliation/profiles":                          {query: "id=<reconciliation_import_profiles-id>"},
	"POST /api/reconciliation/import":                              {body: `{"accountId":"<accounts-id>","profileId":"<reconciliation_import_profiles-id>","filename":"a.csv","content":"日期,金額\n2026-12-10,-1\n","sourceKind":"bank"}`},
	"GET /api/invoices/{id}":                                       isoPath("<expense_invoices-id>"),
	"GET /api/invoices/{id}/candidates":                            {path: []string{"<expense_invoices-id>"}, query: "date=2026-12-10"},
	"PATCH /api/invoices/{id}":                                     {path: []string{"<expense_invoices-id>"}, body: `{"transactionId":"<transactions-free>"}`},
	"DELETE /api/account/passkey/{id}":                             isoPath("<passkey_credentials-id>"),
	"PUT /api/account/passkey/{id}":                                {path: []string{"<passkey_credentials-id>"}, body: `{"deviceName":"n"}`},
	"DELETE /api/passkeys/{id}":                                    isoPath("<passkey_credentials-id>"),
	"DELETE /api/account/sessions/{id}":                            isoPath("<login_sessions-id>"),
	"PATCH /api/user/api-tokens/{id}":                              {path: []string{"<api_tokens-id>"}, body: `{"scopes":["accounts:read"]}`},
	"DELETE /api/user/api-tokens/{id}":                             isoPath("<api_tokens-id>"),
	"PATCH /api/user/mcp-credentials/{id}":                         {path: []string{"<mcp_credentials-id>"}, body: `{"allowCreate":true}`},
	"DELETE /api/user/mcp-credentials/{id}":                        isoPath("<mcp_credentials-id>"),
	"PATCH /api/user/mcp-oauth-connections/{clientId}":             {path: []string{"<mcp-client>"}, body: `{"allowCreate":true}`},
	"DELETE /api/user/mcp-oauth-connections/{clientId}":            isoPath("<mcp-client>"),
	"PATCH /api/user/webhooks/{id}":                                {path: []string{"<webhook_subscriptions-id>"}, body: `{` + isoWebhook + `,"active":false}`},
	"DELETE /api/user/webhooks/{id}":                               isoPath("<webhook_subscriptions-id>"),
	"GET /api/user/webhooks/deliveries":                            {query: "subscriptionId=<webhook_subscriptions-id>"},
	"GET /api/user/data-audit":                                     {query: "user_id=<user>"},
	"PUT /api/user/report-schedules/{id}":                          {path: []string{"<report_schedules-id>"}, body: `{"freq":"monthly","hour":3,"ledgerId":"<ledger>"}`},
	"POST /api/user/report-schedules":                              {body: `{"freq":"daily","ledgerId":"<ledger>"}`},
	"DELETE /api/user/report-schedules/{id}":                       isoPath("<report_schedules-id>"),
	"DELETE /api/push/subscriptions/{id}":                          isoPath("<web_push_subscriptions-id>"),
	"POST /api/push/unsubscribe":                                   {body: `{"endpoint":"<web_push_subscriptions-endpoint>"}`},

	"PATCH /api/v1/accounts/{id}":              {path: []string{"<accounts-card>"}, body: `{"name":"n","linkedBankId":"<accounts-id>"}`},
	"POST /api/v1/accounts":                    {body: `{"name":"n","category":"credit_card","currency":"TWD","linkedBankId":"<accounts-id>"}`},
	"DELETE /api/v1/accounts/{id}":             isoPath("<accounts-broker>"),
	"POST /api/v1/categories":                  {body: `{"name":"n","type":"expense","color":"#123456","parentId":"<categories-parent>"}`},
	"PATCH /api/v1/categories/{id}":            {path: []string{"<categories-id>"}, body: `{"name":"n","parentId":"<categories-parent>"}`},
	"DELETE /api/v1/categories/{id}":           isoPath("<categories-unused>"),
	"PATCH /api/v1/tags/{id}":                  {path: []string{"<transaction_tags-id>"}, body: `{"name":"n"}`},
	"DELETE /api/v1/tags/{id}":                 isoPath("<transaction_tags-id>"),
	"GET /api/v1/transactions":                 {query: "accountId=<accounts-id>&categoryId=<categories-id>"},
	"GET /api/v1/transactions/{id}":            isoPath("<transactions-id>"),
	"POST /api/v1/transactions":                {body: `{` + isoTx + `,"categoryId":"<categories-id>","accountId":"<accounts-id>"}`},
	"PATCH /api/v1/transactions/{id}":          {path: []string{"<transactions-id>"}, body: `{` + isoTx + `,"categoryId":"<categories-id>","accountId":"<accounts-id>","tagIds":["<transaction_tags-id>"]}`},
	"DELETE /api/v1/transactions/{id}":         isoPath("<transactions-id>"),
	"PATCH /api/v1/transactions/{id}/category": {path: []string{"<transactions-id>"}, body: `{"categoryId":"<categories-id>","expectedCategoryId":"<categories-id>"}`},
	"GET /api/v1/invoices/{id}":                isoPath("<expense_invoices-id>"),
	"GET /api/v1/invoices/{id}/candidates":     {path: []string{"<expense_invoices-id>"}, query: "date=2026-12-10"},
	"PATCH /api/v1/invoices/{id}":              {path: []string{"<expense_invoices-id>"}, body: `{"transactionId":"<transactions-free>"}`},
	"PATCH /api/v1/webhooks/{id}":              {path: []string{"<webhook_subscriptions-id>"}, body: `{` + isoWebhook + `,"active":false}`},
	"DELETE /api/v1/webhooks/{id}":             isoPath("<webhook_subscriptions-id>"),
	"GET /api/v1/webhooks/deliveries":          {query: "subscriptionId=<webhook_subscriptions-id>"},
}

// isoLedgerCases 的對照組要用共用帳本。memberyi 是乙帳本裡的另一位成員。
var isoLedgerCases = map[string]isoCase{
	"PATCH /api/ledgers/{ledgerId}":              {path: []string{"<ledger>"}, body: `{"name":"n"}`},
	"DELETE /api/ledgers/{ledgerId}":             {path: []string{"<ledger>"}, body: `{"confirmName":"<financial_ledgers-name>"}`}, // 還有別的成員，對照組會是 409
	"GET /api/ledgers/{ledgerId}/audit":          isoPath("<ledger>"),
	"GET /api/ledgers/{ledgerId}/invitations":    isoPath("<ledger>"),
	"GET /api/ledgers/{ledgerId}/members":        isoPath("<ledger>"),
	"DELETE /api/ledgers/{ledgerId}/invitations": {path: []string{"<ledger>"}, body: `{"invitationId":"<ledger_invitations-id>"}`},
	"POST /api/ledgers/invitations/decline":      {body: `{"invitationId":"<ledger_invitations-id>"}`},
	"PATCH /api/ledgers/{ledgerId}/members":      {path: []string{"<ledger>"}, body: `{"userId":"memberyi","role":"viewer"}`},
	"DELETE /api/ledgers/{ledgerId}/members":     {path: []string{"<ledger>"}, body: `{"userId":"memberyi"}`},
	"POST /api/ledgers/{ledgerId}/transfer":      {path: []string{"<ledger>"}, body: `{"userId":"memberyi"}`},
	"POST /api/ledgers/{ledgerId}/members":       {path: []string{"<ledger>"}, body: `{"email":"new@example.test","role":"viewer"}`}, // 測試不寄信，對照組會是 503
	"POST /api/ledgers/{ledgerId}/leave":         isoPath("<ledger>"),                                                                // 擁有者不能離開，對照組會是 409
}

// isoNoOwner 是帶有 {…}、但內容不是某個人的識別碼的操作，以及只有管理員能用的操作。
// 後者甲一律得到 403，仍會照樣送出乙的識別碼。
var isoNoOwner = map[string]string{
	"GET /api/exchange-rates/{currency}": "幣別", "PUT /api/exchange-rates/{currency}": "幣別", "DELETE /api/exchange-rates/{currency}": "幣別",
	"GET /api/twse/stock/{symbol}":                  "股票代號",
	"DELETE /api/admin/line-expense-reminders/{id}": "已退役", "PUT /api/admin/line-expense-reminders/{id}": "已退役", "POST /api/admin/line-expense-reminders/{id}/run-now": "已退役",
	"PUT /api/admin/users/{id}/password":    "已退役",
	"DELETE /api/admin/login-audit/{logId}": "管理員", "DELETE /api/admin/users/{id}": "管理員", "PUT /api/admin/users/{id}": "管理員",
	"DELETE /api/admin/report-schedules/{id}": "管理員", "PUT /api/admin/report-schedules/{id}": "管理員", "POST /api/admin/report-schedules/{id}/run-now": "管理員",
}
