# 手機 App 各版本呼叫的 API

App 不會跟著伺服器更新，所以每個已發布版本用到的操作，v7 都要有。這張表由程式從原始碼產生，不要手動修改：

```bash
# 在專案根目錄取出各版本的 App 原始碼
for v in v6.19.0 v6.17.0 v6.12.0 v6.8.0 v6.5.0 v6.0.0 v5.0.0; do
  mkdir -p /tmp/apps/$v && git archive $v mobile/lib mobile/android mobile/ios | tar -x -C /tmp/apps/$v
done
cd server && go run ./cmd/acceptance app-calls 目前=../mobile $(for v in /tmp/apps/*; do echo "$(basename $v)=$v"; done)
```

目前版本的對照也寫成自動測試（`TestAppCallsAreServed`）。狀態碼、標頭、Cookie、欄位與型別的比較在 `acceptance -run app`。

- 除了 App 內的請求，還包含 Android 桌面小工具（Kotlin）與 iPhone 付款通知擷取（Swift）自己送出的請求。
- `POST /api/recurring/{}/toggle` 是 App 本來就送錯的方法，伺服器從 v5.0.0 起一直只接受 `PATCH`。要在 App 更新時修正，或由伺服器同時接受兩種。

| App 呼叫的 API | 使用的版本 | Go |
| --- | --- | :-: |
| `POST /api/account/link-apple` | 全部 | 有 |
| `DELETE /api/account/passkey/{}` | 全部 | 有 |
| `PUT /api/account/passkey/{}` | 全部 | 有 |
| `GET /api/account/passkeys` | 全部 | 有 |
| `GET /api/account/sessions` | 全部 | 有 |
| `DELETE /api/account/sessions/{}` | 全部 | 有 |
| `DELETE /api/account/settings/delete` | 全部 | 有 |
| `PUT /api/account/settings/display-name` | 全部 | 有 |
| `DELETE /api/account/settings/google` | 全部 | 有 |
| `POST /api/account/settings/language` | v6.0.0、v5.0.0 | 有 |
| `DELETE /api/account/settings/line` | v5.0.0 | 有 |
| `POST /api/account/unlink-apple` | 全部 | 有 |
| `GET /api/accounts` | 全部 | 有 |
| `POST /api/accounts` | 全部 | 有 |
| `POST /api/accounts/credit-card-repayment` | 全部 | 有 |
| `DELETE /api/accounts/{}` | 全部 | 有 |
| `PUT /api/accounts/{}` | 全部 | 有 |
| `GET /api/accounts/{}/cycles` | 全部 | 有 |
| `GET /api/accounts/{}/repayment-cards` | 全部 | 有 |
| `GET /api/admin/login-audit` | 全部 | 有 |
| `GET /api/admin/server-time` | 全部 | 有 |
| `POST /api/admin/server-time/ntp-sync` | 全部 | 有 |
| `POST /api/admin/stock-price-update/run-now` | 全部 | 有 |
| `GET /api/admin/system-settings` | 全部 | 有 |
| `PUT /api/admin/system-settings` | 全部 | 有 |
| `POST /api/admin/transaction-photos/compress` | 全部 | 有 |
| `POST /api/admin/transaction-photos/encrypt` | 全部 | 有 |
| `GET /api/admin/users` | 全部 | 有 |
| `DELETE /api/admin/users/{}` | 全部 | 有 |
| `PUT /api/admin/users/{}` | 全部 | 有 |
| `POST /api/app/auth-ticket/exchange` | 全部 | 有 |
| `GET /api/app/integrity/nonce` | 全部 | 有 |
| `DELETE /api/app/notification-capture` | 目前、v6.19.0、v6.17.0、v6.12.0、v6.8.0、v6.5.0 | 有 |
| `GET /api/app/notification-capture` | 目前、v6.19.0、v6.17.0、v6.12.0、v6.8.0、v6.5.0 | 有 |
| `PUT /api/app/notification-capture` | 目前、v6.19.0、v6.17.0、v6.12.0、v6.8.0、v6.5.0 | 有 |
| `POST /api/app/notification-capture/parse` | 目前、v6.19.0、v6.17.0、v6.12.0、v6.8.0、v6.5.0 | 有 |
| `POST /api/auth/apple` | 全部 | 有 |
| `GET /api/auth/apple/state` | 全部 | 有 |
| `POST /api/auth/google` | 全部 | 有 |
| `GET /api/auth/google/state` | 全部 | 有 |
| `POST /api/auth/line` | v5.0.0 | 有 |
| `GET /api/auth/line/state` | v5.0.0 | 有 |
| `POST /api/auth/logout` | 全部 | 有 |
| `GET /api/auth/me` | 全部 | 有 |
| `GET /api/budgets` | 全部 | 有 |
| `POST /api/budgets` | 全部 | 有 |
| `DELETE /api/budgets/{}` | 全部 | 有 |
| `PUT /api/budgets/{}` | 全部 | 有 |
| `GET /api/categories` | 全部 | 有 |
| `POST /api/categories` | 全部 | 有 |
| `DELETE /api/categories/{}` | 全部 | 有 |
| `PUT /api/categories/{}` | 全部 | 有 |
| `GET /api/changelog` | 全部 | 有 |
| `GET /api/config` | 全部 | 有 |
| `GET /api/credit-card-repayment-summaries/{}` | 全部 | 有 |
| `GET /api/dashboard` | 全部 | 有 |
| `GET /api/exchange-rates` | 全部 | 有 |
| `GET /api/invoices/{}` | 目前、v6.19.0、v6.17.0 | 有 |
| `PATCH /api/invoices/{}` | 目前、v6.19.0、v6.17.0 | 有 |
| `GET /api/ledgers` | 全部 | 有 |
| `POST /api/ledgers` | 全部 | 有 |
| `POST /api/ledgers/invitations/accept` | 全部 | 有 |
| `POST /api/ledgers/{}/leave` | 全部 | 有 |
| `GET /api/ledgers/{}/members` | 全部 | 有 |
| `GET /api/recurring` | 全部 | 有 |
| `POST /api/recurring` | 全部 | 有 |
| `DELETE /api/recurring/{}` | 全部 | 有 |
| `PUT /api/recurring/{}` | 全部 | 有 |
| `POST /api/recurring/{}/toggle` | 全部 | v6 也沒有 |
| `GET /api/reports` | 全部 | 有 |
| `GET /api/stock-dividends` | 全部 | 有 |
| `POST /api/stock-dividends` | 全部 | 有 |
| `POST /api/stock-dividends/sync` | 全部 | 有 |
| `DELETE /api/stock-dividends/{}` | 全部 | 有 |
| `PUT /api/stock-dividends/{}` | 全部 | 有 |
| `GET /api/stock-realized` | 全部 | 有 |
| `GET /api/stock-recurring` | 全部 | 有 |
| `POST /api/stock-recurring` | 全部 | 有 |
| `POST /api/stock-recurring/process` | 全部 | 有 |
| `DELETE /api/stock-recurring/{}` | 全部 | 有 |
| `PUT /api/stock-recurring/{}` | 全部 | 有 |
| `PATCH /api/stock-recurring/{}/toggle` | 全部 | 有 |
| `GET /api/stock-settings` | 全部 | 有 |
| `PUT /api/stock-settings` | 全部 | 有 |
| `GET /api/stock-transactions` | 全部 | 有 |
| `POST /api/stock-transactions` | 全部 | 有 |
| `DELETE /api/stock-transactions/{}` | 全部 | 有 |
| `PUT /api/stock-transactions/{}` | 全部 | 有 |
| `GET /api/stocks` | 全部 | 有 |
| `POST /api/stocks` | 全部 | 有 |
| `POST /api/stocks/batch-fetch` | 全部 | 有 |
| `POST /api/stocks/batch-price` | 全部 | 有 |
| `DELETE /api/stocks/{}` | 全部 | 有 |
| `PUT /api/stocks/{}` | 全部 | 有 |
| `GET /api/transactions` | 全部 | 有 |
| `POST /api/transactions` | 全部 | 有 |
| `POST /api/transactions/receipt-ocr` | 全部 | 有 |
| `POST /api/transactions/transfer` | 全部 | 有 |
| `DELETE /api/transactions/{}` | 全部 | 有 |
| `PUT /api/transactions/{}` | 全部 | 有 |
| `GET /api/transactions/{}/attachments` | 全部 | 有 |
| `POST /api/transactions/{}/attachments` | 全部 | 有 |
| `DELETE /api/transactions/{}/attachments/{}` | 全部 | 有 |
| `GET /api/transactions/{}/attachments/{}/file` | 全部 | 有 |
| `POST /api/transactions/{}/restore-ai-created` | 全部 | 有 |
| `GET /api/transactions/{}/restore-ai-note` | 全部 | 有 |
| `POST /api/transactions/{}/restore-ai-note` | 全部 | 有 |
| `GET /api/user/login-audit` | 全部 | 有 |
| `GET /api/user/report-schedules` | 全部 | 有 |
| `POST /api/user/report-schedules` | 全部 | 有 |
| `DELETE /api/user/report-schedules/{}` | 全部 | 有 |
| `PUT /api/user/report-schedules/{}` | 全部 | 有 |
| `GET /api/user/settings/dashboard` | 目前、v6.19.0 | 有 |
| `GET /api/user/settings/default-currency` | 全部 | 有 |
| `PUT /api/user/settings/default-currency` | 全部 | 有 |
| `GET /api/user/settings/pinned-currencies` | 全部 | 有 |
| `PUT /api/user/settings/pinned-currencies` | 全部 | 有 |

共 117 個操作，比對 8 個版本，Go 少了 0 個。
