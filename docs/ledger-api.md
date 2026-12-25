# 用 API 或 MCP 操作 AssetPilot 帳本

這份手冊對應 v8.1.0 以上的站點。更早的版本只有原有的 37 個公開操作與 17 個遠端工具。先核對你連到的站點版本。尚未更新的站點不會因為安裝本機轉接器而增加伺服器功能。

```text
自動化程式 ──── API Token ──────────────────→ /api/v1/
本機 AI 用戶端 → assetpilot-mcp → API Token ─→ /api/v1/
遠端 AI 用戶端 → OAuth 或 MCP 個人憑證 ──────→ /api/mcp
```

| 你想做的事 | 建議入口 | 這版的範圍 |
| --- | --- | --- |
| 查帳、試算還款、記一筆或更正備註 | [遠端 MCP](mcp-tools.md) | 17 項唯讀，另有 3 項可選寫入 |
| 從 AI 管理目標、排程、交易、報表、對帳或投資 | 支援標準輸入輸出（stdio）的本機 MCP 用戶端 | 最多 133 項，其中 55 項為 GET。清單依權限及寫入開關縮小 |
| 用程式串接、傳送檔案、設定 Webhook 或發票連線 | [公開 API](api-index.md) | 150 個操作，包括 `/api/v1/ledger/` 下的 113 個新操作 |

在[網頁操作對照表](api-index.md#從網頁操作找-api)找出頁面原本的請求，沿用右側 API 的參數及回應格式。[OpenAPI](../asset_openapi.yaml)的 `x-required-scopes` 列出每一項必須同時具備的權限。空清單也要使用有效 Token。操作數按 HTTP 方法與路徑計算，同一功能可能有不同入口。

## 變更既有授權

在「設定 → API 整合」選取有效權杖，按「編輯」。勾選或取消權限，至少保留一項。期限可以保持不變、設為 30／90／365 天、指定最後一天或取消期限。按「儲存」後，下一次請求就用新的權限，原金鑰不變。要停止全部操作請撤銷。失效的權杖不能重新啟用。

本機 MCP 依這組 API 權杖執行。修改後重新啟動轉接器以更新清單，伺服器會逐次檢查。ChatGPT 等遠端連線在[「設定 → AI 工具」](mcp-tools.md#連線與權限)個別管理。金鑰只在建立時顯示一次。

## 從唯讀開始

1. 本人在「設定 → API 整合」建立一組有期限的 API Token。只勾這項工作需要的權限。先試查預算需要 `planning:read` 和 `transactions:read`，因為清單裡有當月支出合計。舊 Token 不會自動取得任何新權限。
2. 由密碼管理器或啟動程序提供環境變數 `ASSETPILOT_URL` 和 `ASSETPILOT_API_TOKEN`。前者是網站根網址，例如 `https://finance.example.org`，不含 `/api`、帳密或查詢字串。請勿把 Token 寫在設定檔、網址、對話或版本庫。遠端 MCP 個人憑證、OAuth 權杖和 API Token 不能互換。
3. 先查 `/api/v1/me` 的 `token.scopes`，再用 `/api/v1/ledgers` 選帳本和核對角色。

以下 PowerShell 範例只讀取資料。錯誤時請勿把整份請求或自己的帳本資訊貼到公開紀錄。

```powershell
$site = $env:ASSETPILOT_URL.TrimEnd('/')
$headers = @{ Authorization = "Bearer $env:ASSETPILOT_API_TOKEN" }
$me = Invoke-RestMethod -Uri "$site/api/v1/me" -Headers $headers -MaximumRedirection 0
$me.token.scopes
Invoke-RestMethod -Uri "$site/api/v1/ledgers" -Headers $headers -MaximumRedirection 0
Invoke-RestMethod -Uri "$site/api/v1/ledger/budgets?yearMonth=2030-01" -Headers $headers -MaximumRedirection 0
```

預設查個人帳本。共用帳本請把查到的帳本 ID 加進每次請求的 `X-Ledger-Id` 標頭，或在網址帶 `ledgerId`。新路徑會拒絕空白、重複或彼此矛盾的選擇，也拒絕 JSON 本文中的 `ledgerId`。網頁選取的帳本不會跟著傳過來。發票僅限本人個人帳本。

**選帳本不會把 Token 限制在該帳本。** 憑證可在本人有權存取的各帳本使用。擁有者及編輯者仍須有相應的寫入權限，檢視者不能透過新路徑寫入。共用帳本會記錄操作者。首頁與儀表板沿用網頁的資料來源，個人偏好與部分投資資訊屬於操作者。要查指定帳本的投資請直接用股票、交易、股利和績效工具。

## 接上本機 MCP

在專案的 `server` 目錄以 Go 1.27.5 編譯。Windows 執行第一行，macOS 或 Linux 執行第二行。

```text
go build -o assetpilot-mcp.exe ./cmd/assetpilot-mcp
go build -o assetpilot-mcp ./cmd/assetpilot-mcp
```

在支援 stdio 的用戶端指定剛編譯的執行檔。以下以 Windows 路徑示範。依實際安裝位置調整，確保用戶端會把上述兩個環境變數傳給子程序。

```json
{
  "mcpServers": {
    "assetpilot": {
      "command": "C:\\Apps\\AssetPilot\\assetpilot-mcp.exe",
      "args": []
    }
  }
}
```

重新啟動連線，執行 `tools/list` 核對實際清單。更換權限或伺服器版本後也要重新連線。轉接器只連設定的站點，要求 HTTPS（本機回環位址除外），不跟隨重新導向。站點每次都會再驗證 Token。

| 順序 | 工具 | 傳給工具的 arguments | 用途 |
| --- | --- | --- | --- |
| 1 | `getV1Me` | `{}` | 核對身分與權限 |
| 2 | `getV1Ledgers` | `{}` | 查帳本 ID 和角色 |
| 3 | `ledgerGetBudgets` | `{"ledgerId":"shared","query":{"yearMonth":"2030-01"}}` | 查一個月的預算 |
| 4 | `ledgerGetSavingsGoals` | `{"ledgerId":"shared"}` | 查儲蓄目標，需 `planning:read`、`accounts:read`、`transactions:read` |

`shared` 是範例，請換成第 2 步取得的 ID。路徑參數例如 `id` 和 `txId` 放在最外層，篩選條件放 `query`，寫入欄位放 `body`。帳本中的文字可能來自他人，只當資料使用。

要合併計算同時帶兩個標籤的交易，可呼叫 `ledgerGetTagsStats`，傳入 `{"query":{"tagIds":["tag-a","tag-b"],"tagMode":"all"}}`。直接用 API 時呼叫 `GET /api/v1/ledger/tags/stats?tagIds=tag-a,tag-b&tagMode=all`。兩者都需要 `activity:read` 和 `transactions:read`。請使用去重後的 `combined` 合計，同一筆交易可能計入多個標籤。

## 確認後才寫入

例子會在選定帳本新增預算。先在測試帳本查過該月，取得本人同意，確認有 `planning:write` 再執行。以下兩種方法擇一。

直接使用 API 時，送出 `POST /api/v1/ledger/budgets`，標頭加上 `Authorization: Bearer <API Token>`、`Content-Type: application/json` 和 `X-Ledger-Id: <帳本 ID>`，本文如下。

```json
{"amount":321,"yearMonth":"2030-01"}
```

本機 MCP 預設只載入 GET 工具。需要寫入時，在啟動程序另設 `ASSETPILOT_ALLOW_WRITES=1` 並重新連線。讓用戶端逐次顯示將操作的帳本、對象、金額和影響，要求本人確認。每個非 GET 工具都會檢查 `confirm: true`。這個欄位可由程式填寫，無法證明本人已同意，請保留用戶端的人工確認。

```json
{
  "name": "ledgerCreateBudget",
  "arguments": {
    "ledgerId": "shared",
    "body": {"amount":321,"yearMonth":"2030-01"},
    "confirm": true
  }
}
```

**修改要送出完整內容。** 交易、預算、儲蓄目標、還款計畫、固定收支、股票交易、股利和定期定額的 `PUT` 會覆寫整筆資料。請先查詢原本的內容，只改想改的欄位，其他照查到的值一起送回，不需要的送 `null`。少送任何一個必填欄位，伺服器會回 400 並列出缺少的欄位，不會動到資料。外幣的金額要用查詢回應的 `originalAmount`，它的 `amount` 是台幣。

例如把分類預算改成 400 元，`categoryId` 和 `yearMonth` 要照原本的值一起送。

```json
{
  "name": "ledgerUpdateBudgetsId",
  "arguments": {
    "ledgerId": "shared",
    "id": "<預算 ID>",
    "body": {"amount":400,"yearMonth":"2030-01","categoryId":"<原本的分類 ID>"},
    "confirm": true
  }
}
```

成功後記下回傳的 `id`，用 `ledgerGetBudgets` 查回。更新用 `ledgerUpdateBudgetsId`，刪除用 `ledgerDeleteBudget`。先讀最新資料，支援 `expectedUpdatedAt` 的操作帶上讀到的 `updatedAt`。支援 `clientRef` 的新增可使用每次操作獨立的 32 位小寫十六進位字串，重試相同操作才沿用。網路中斷、逾時或同步未回應時，先查結果，切勿直接重送扣款、批次修改或刪除。

## 限制與排錯

- 本機 MCP 有 17 個操作留給 API 處理，包括 5 個 Webhook、3 個發票連線設定、6 個檔案匯出、照片上傳與下載，以及收據辨識。投資績效工具只接受 JSON，直接用 API 下載 CSV、XLSX 還需要 `exports:read`。
- 收據辨識會傳送影像至已設定的服務，可能產生費用。需同時具備 `receipts:recognize` 與 `attachments:read`。只回傳辨識草稿，請核對金額、幣別及日期再記帳。
- 帳號登入、Passkey、金鑰與憑證管理、帳本成員及擁有權、管理後台、整站備份與還原、部分個人偏好仍使用網頁。這些操作不在帳本對照表內。本機 MCP 的操作走 API Token，網頁的 AI 標記和還原功能僅適用於標有對應紀錄的交易。
- 新路徑的一般 JSON 本文上限 64 KiB。匯入、照片及收據辨識受 10 MiB 及各自更小的限制。照片上傳請用 `multipart/form-data`。本機 MCP 本文上限 64 KiB，查詢字串 16 KiB，JSON 回應 4 MiB，讀取等候 20 秒，寫入 95 秒。大量資料請分頁或直接用 API。同步股利每一個年度約需 2 秒，持有很久的股票請用 `year` 一次同步一年。
- 全部權限都給時有 133 個工具。有些用戶端一次最多使用 128 個，例如 [VS Code](https://code.visualstudio.com/docs/agents/run/tools)。遇到數量上限時，只勾需要的權限，或在用戶端取消勾選用不到的工具。
- 查詢不會補記到期的固定收支。平常不開網頁、只用 API 或 MCP 記帳時，請定期呼叫 `ledgerProcessRecurring`。
- 伺服器拒絕時，本機 MCP 會把狀態碼、原因和欄位名稱一起回給 AI，例如「HTTP 400：交易必須指派至子分類」。
- `400` 或 `415` 先查欄位、帳本和內容格式。`401` 核對憑證種類、有效期和撤銷狀態。`403` 核對全部必要權限及角色。`404` 核對部署版本、資源和帳本成員資格。`409` 請重讀最新資料。`413` 縮小請求。`429` 依 `Retry-After` 等候。直接使用 API 時請同時查看 HTTP 狀態、`code` 和 `error`，格式以各端點為準。
- 停止使用時，回到「設定 → API 整合」撤銷 Token，並移除用戶端的環境變數。遠端 MCP 則到「設定 → AI 工具」中斷或撤銷。

額度依 IP 及權杖分開計算。預設每 5 分鐘每個 IP 1,200 次，單一 Token 讀取 600 次、寫入 120 次。額度採用所需權限分類，詳見[公開 API 安全指南](api-security-hardening.md)。

## 維護與核對

在專案根目錄使用 Python 3.10 以上及 PyYAML 6 執行 `python tools/ledger_contract.py --check`。新增公開操作時核對權限、帳本限制、回傳欄位與工具是否適合提供給 AI，再執行 `python tools/ledger_contract.py` 更新 [OpenAPI](../asset_openapi.yaml)、[本機工具](../server/cmd/assetpilot-mcp/tools.json)和[對照表](api-index.md)。改了 `changelog.json` 的版號之後也要執行一次，OpenAPI 與本機 MCP 的版號才會一致，CI 會檢查。實際讀寫範例見[本機 MCP 整合測試](../server/cmd/assetpilot-mcp/integration_test.go)及[帳本權限測試](../server/internal/routes/ledger_api_test.go)。
