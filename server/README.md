# AssetPilot Go 伺服器

目前只提供相容性測試。正式請求仍由 Next.js 處理，`cmd/assetpilot` 會直接結束。固定收支範例只驗證同時寫入時的鎖定行為，尚未涵蓋外幣、手續費與分類檢查。

## 本機驗證

在沒有正式 `.env` 的工作目錄安裝 Node 24、Go 1.27.5 和 PostgreSQL 17。使用獨立的測試資料庫與限於該庫的帳號。測試只讀取 `TEST_DATABASE_URL`，拒絕未設定、帶有查詢參數或名稱不以 `_test`、`_e2e` 結尾的連線。每個案例使用自己的 schema，結束時只清除自己建立的 schema。

在儲存庫根目錄執行下列指令。範例使用本機測試用的帳號與連接埠。

```sh
npm ci
cd server
export TEST_DATABASE_URL=postgresql://assetpilot:assetpilot@127.0.0.1:55432/go_test
node testdata/gen.mjs .. testdata/golden
node testdata/compare-golden.mjs testdata/golden
go mod verify
go mod tidy -diff
go vet ./...
go test -race -count=1 -v ./...
go test -race -count=10 ./internal/store
```

標準答案由 Node 產生。JWT 和 Passkey 使用合成資料，每次重建，檔案留在本機。Go 簽發的測試 JWT 經標準輸入交給 Node 驗證。靜態頁面測試預設使用記憶體中的檔案，可用 `TEST_NEXT_OUT` 指向 Next.js 匯出目錄。

CI 在原生 Linux amd64 與 arm64 執行，另跑 `golangci-lint` 與 `govulncheck`。變更 Node 參考實作或 Go 程式時都要重跑比對。

### 資料庫就緒與併發測試

CI 分別在 Go、網頁與 E2E 指定的測試庫執行 `SELECT 1`。只檢查 PostgreSQL 是否接受連線時，資料庫名稱寫錯仍可能通過。

應用程式的 `store.Open` 建立連線時限維持 5 秒。隔離測試庫可以等 30 秒，仍要核對實際資料庫名稱才會建立測試資料。固定收支和持股測試會同時借出並持有 20 條連線，核對 20 個不同的 PostgreSQL 後端程序，再歸還所有連線。未備妥 20 條就讓該案例失敗，不執行後續的併發請求。

在 `server/` 執行下列指令可單獨重跑三個併發案例。CI 的 `go test -race` 也會執行這些測試。

```sh
go test -race -count=1 -v -run '^Test(RecurringGeneratedOnce|NoOversell|ConcurrentStockDeletion)$' ./internal/store
```

每個案例在兩個獨立的測試 schema 分別跑 `unlocked` 和 `locked`，各用 20 個請求，在讀取狀態與寫入之間等 20 毫秒。若未上鎖的對照組沒有重現重複寫入、超賣或刪除後持股為負，對應案例會失敗。實際重複筆數受排程影響。

| 案例 | 未上鎖的對照組 | 上鎖後 |
| --- | --- | --- |
| `TestRecurringGeneratedOnce` | 多個請求寫入，總筆數超過 11 筆 | 只有 1 個請求寫入，1 月 31 日及 2 至 11 月各月 28 日各一筆 |
| `TestNoOversell` | 成功賣出的總股數超過原有的 1,000 股 | 只賣出 1 筆 1,000 股，庫存為 0 |
| `TestConcurrentStockDeletion` | 已買 20 股、賣 19 股，同時刪除不同買進紀錄後持股為負 | 只刪除 1 筆 1 股的買進，剩餘 19 股買進與 19 股賣出，持股為 0 |

固定收支兩組都呼叫 `GenerateOne`。只有測試用的交易包裝會在對照組移除排程查詢末尾的 `FOR UPDATE`，兩組都核對 11 個日期、請求回報和資料庫筆數，再以一般連線池執行一次，必須新增 0 筆。持股測試另核對資料庫賣出筆數和剩餘股數。這些案例使用簡化資料表，完整 API 移植時仍須驗證實際路由。

要重現較慢的初次連線，可在一次性 PostgreSQL 17 測試容器的啟動參數加入 `-c pre_auth_delay=6`。在 `server/` 以該庫的 `TEST_DATABASE_URL` 執行 `go test -race -count=1 -v -run '^TestRecurringGeneratedOnce$/^locked$' ./internal/store`。應先印出 `ready: 20 PostgreSQL backends`，再通過 11 期各一筆的檢查。只在拋棄式測試容器使用這個延遲參數。

### STK-04 股票交易刪除

單筆和批次刪除共用同一規則。在交易內鎖定帳本擁有者，取出屬於該擁有者的目標紀錄，先保護合成交易和必要的當沖買進。排除整批目標後，讓 PostgreSQL 以 `NUMERIC` 逐檔、逐日加總買賣，再按日期累計。當日內的買賣可相抵，往後的補買不能抵銷先前的短缺。只要有一天持股為負，整批回 400，指出最早發生的日期，所有紀錄保留。一起刪除相互抵銷的買賣，若剩餘持股合法就會成功。

在隔離的 PostgreSQL 測試庫設定好 `DATABASE_URL` 與 `TEST_DATABASE_URL` 後，於專案根目錄執行下列指令。

```sh
npm run test:tw-stock-drip-day-trade
(cd server && go test -race -count=1 -v -run StockDeletion ./internal/store)
```

Node 的三項 STK-04 測試對應 Go 的 `TestStockDeletion`，當沖和股利合成交易保護對應 `TestStockDeletionProtections`。Go 的 `stocks.DeleteTransactions` 已通過 PostgreSQL 測試。正式 HTTP 仍由 Node 處理，階段 3 接上 Go 路由時，需把 `NegativeHoldingError` 對應到 400 與相同錯誤文字，再重跑雙站比對。其他寫入路徑接手時也須使用相同的股票擁有者鎖。

## 標準答案的版本管理

`testdata/reference.json` 記錄 23 組案例的筆數與 SHA-256 摘要。每組至少 2,000 筆，原始測資約 32 MiB，重跑時由 Node 產生。新產生的檔案若有缺漏、額外檔案或內容不同，比對指令會失敗。JWT、Passkey、加密資料每次都重新簽發或加密，摘要只比較固定輸入和驗證結果。CSV 和 Big5 OFX 測試先以指定編碼解碼檔案，再呼叫現有解析器。

只有在確認參考行為或測試案例刻意改變後，才用 `node testdata/compare-golden.mjs --record testdata/golden` 重建摘要，並在 PR 說明差異。CI 只讀取已提交的摘要。現階段 Go 逐筆驗證原有十組，另十三組提供後續移植各模組時使用。

### 美西時區和固定收支

`user-time.json` 原有 2,000 筆、七個時區。另以 Node 的 `__setNowMs` 固定洛杉磯時間，為閏日結束、五月一日、元旦和兩次夏令時間切換各增加兩筆。每次比較切換前 1 毫秒與當下的日期、月份、星期及時分。重建摘要和一般比對都會先執行 `testdata/check-user-time.mjs`。

建置後執行 `node server/testdata/parity/local.mjs --partial --only=core`。這組測試會在同一個臨時 PostgreSQL 17 容器另建 `parity_recurring_test`。它有自己的程式、測試帳號、時鐘與資料。啟動器只把本機測試庫傳給子程序，自動排程暫停，主動呼叫 Node 路由函式並查驗資料表。測試失敗會中止整組驗收。

| 案例 | 資料庫和路由預期結果 |
| --- | --- |
| REC-02 | 2025-10-30 首次入帳後以 PATCH 停用。至隔年四月底仍只有一筆，重新啟用補登六筆。跨過二月後沿用每月 28 日。重跑新增零筆 |
| REC-03 | 到期前透過 DELETE 移除其中一個測試帳戶，保留另一個。到期時連跑兩次沒有交易，`needs_attention` 為 1，`last_generated` 仍為空 |
| REC-04 | 洛杉磯 2026-05-01 午夜前 1 毫秒、午夜及立即重跑，POST 回報新增筆數依序為 0、1、0。入帳日與排程日都是 5 月 1 日 |

這三組是目前 Node 的參考行為，未計入雙站 HTTP 請求總數。Go 接手時區與固定收支時，須重跑相同時點、路由和資料庫檢查。

### IMP-01 銀行 CSV 對帳檔

`csv.json` 保留原本 2,000 筆，另加 12 個具名案例。每筆包含原始位元組的 Base64、編碼與欄位設定。測試用指定編碼解碼，保留 UTF-8 BOM 交給現行 Node 解析器處理。結果來自 `parseReconciliationCsv`。整檔無法解析時保留錯誤文字，單列壞掉時則保留可用列與錯誤列號。比對和重建摘要都會執行 `testdata/check-csv.mjs`，涵蓋借貸分欄、空檔、略過全部資料、缺欄、錯誤設定及超過 20,000 筆上限。

`investments` 測試組沿用其中四份檔案。和目前的對帳 API 一樣，請求的 `content` 是解碼後的文字。Big5 位元組在送出 JSON 前轉為中文。兩個站各自核對回應，再查詢各自的 PostgreSQL 測試庫。

| 檔案 | 預期 |
| --- | --- |
| UTF-8 BOM、10,000 筆、摘要含逗號 | 200，逐列核對原始列號、日期、借貸方向、金額與摘要 |
| 同一份檔案再加一列只有日期的資料 | 400，指出第 10,002 列金額空白，前 10,000 筆也不寫入 |
| 標題只有日期 | 400，列出缺少金額和摘要，不建立對帳紀錄 |
| Big5、會計括號負數與小數 | 200，兩筆摘要均為「中文」，支出 1,234.5、收入 0.5 |

在專案根目錄完成 `npm run build` 後，用 `node server/testdata/parity/local.mjs --partial --only=investments` 單跑。完整驗收仍需執行全部組別。Go 匯入模組接手時，需用同一份標準答案逐筆比對，再驗證兩站的寫入結果。

### OFX 銀行、信用卡和投資對帳檔

`ofx.json` 沿用原本 2,000 筆並追加 11 筆具名案例。標準答案都由現行的 `parseOfx` 計算。Big5 案例保留原始位元組與解碼後文字，對帳 API 收到的是文字。比對及重建摘要前，`testdata/check-ofx.mjs` 會檢查下列六種對帳檔，另驗證極小與極大金額、空檔、缺少根節點、20,000 筆全收與 20,001 筆拒絕。

| `investments` 中的 OFX 檔案 | 現行 Node 預期結果 |
| --- | --- |
| `bank-big5` | 1.x 省略葉標籤結尾。四列中略過不存在的日期及錯誤金額，保留兩筆美元交易和中文摘要 |
| `card-bom` | 2.x 含命名空間與 UTF-8 BOM。正數為刷卡消費，負數為退款，保留帳單區間並還原 XML 跳脫字元 |
| `broker` | 五筆買賣、收入、費用及現金交易，另計兩筆 TRANSFER、一筆 MARGININTEREST 和一筆 CLOSUREOPT |
| `mixed` | 同檔含銀行和信用卡，整份來源為信用卡。正數、負數與零依各自聲明判斷方向，零元在銀行為收入，在信用卡為支出 |
| `bad-rows` | 沒有可用交易，回 400，本文只有 `error` |
| `missing-statement` | 缺少帳戶對帳聲明，回 400，包含 `error`、`message` 和 `failedAt` |

沿用上方的 `investments` 指令。每站獨立核對四份對帳紀錄、十五筆明細的日期、方向、金額和摘要，以及六筆匯入稽核。兩個 400 案例都要留下解析失敗稽核，不能建立對帳紀錄。階段 2.6 接上 Go 後須重跑相同請求。

### IMP-02、IMP-03 交易匯入

CSV 對帳和交易匯入的壞列處理不同。交易匯入會略過無效資料，保留其他有效列。寫入途中資料庫斷線時，整筆資料庫交易必須回滾。

在專案根目錄完成 `npm run build` 後，以 `node server/testdata/parity/local.mjs --partial --only=core` 單跑。這組測試會從空白容器建立兩個獨立的 PostgreSQL 測試庫。測試觸發器只在這兩個庫遇到指定的合成交易時才會中斷自己的連線，不會安裝到應用程式的資料表。

1. IMP-02 匯入三筆，在第二筆已經寫入且能讀到第一筆時中斷該連線。預期 500、`failedAt=writing` 並有一筆失敗稽核。重送同一批須成功新增三筆，略過零筆。測試用序列不受回滾影響，可證明第二筆實際執行了兩次。
2. IMP-03 送出四列，包含兩列相同的交易及一筆無效金額。首次新增兩筆、略過兩筆。整份重送新增零筆、略過四筆。兩次都要指出第 4 列金額無效。逐站查核實際寫入的五筆交易與各次稽核。

Node 的 PostgreSQL 背景執行緒分別處理連線和連線池的錯誤事件。連線中斷時仍將查詢失敗回報給呼叫端，不自動重送寫入。Go 在階段 2.6 接手時，也須以同一組請求驗證回滾、匯入鎖釋放與重送結果。

### 投資績效

`performance.json` 保留原本 2,000 筆跨閏日的四天案例，另加 12 筆有 `scenario` 名稱的年度案例。全部由現行 Node 的 `buildPerformanceReport` 和 `valuePortfolioAt` 計算。期初持股以前一年的最後一天收盤價估值，`daily[0]` 是 1 月 1 日，`trend[0]` 是期初，其餘 12 筆是月底。賣出案例的 `realizedPl` 由呼叫端傳入，持股成本計算另由 FIFO 案例驗證。

比對與重建摘要都會執行 `testdata/check-performance.mjs`，檢查下列情境。Go 的績效計算待移植。

- 平年和閏年同樣上漲 10% 時，依實際天數計算的年化報酬率（XIRR）分別為 `0.10000000` 和 `0.09971359`。另驗證虧損與持平。
- 部分賣出和清倉都扣除當期手續費與稅。賣出淨額為零時沒有資金進出，淨額為負時差額列為投入。
- 年底沿用七天前的報價仍可估值。相隔八天時，最後一天淨值為 `null`，時間加權報酬率（TWR）資料不全，XIRR 缺少估值。
- 美元持股的兩個案例另存 `out.fx`。匯率為 32 時，1,100 美元換算為 35,200 元台幣。缺少匯率時，換算摘要為 `null`，美元摘要保持相同。

## 背景工作交接

目前 Go 尚未執行背景工作，請保持 `ASSETPILOT_GO_JOBS` 未設定。Node 會繼續依原設定處理全部工作。這個變數只讓 Node 跳過指定的自動工作，不會啟動 Go、切換手動 API 或停止寫入 Webhook 待送佇列。

將來 Go 對應功能通過驗證後，先停止舊執行程序，再於同一次重啟切換路由和工作。各執行個體須使用相同清單。若要退回，先停用該項 Go 工作，再移除清單中的名稱並重啟 Node。過渡期間保持金鑰輪替暫停，包含手動輪替。

| 觸發方式 | 可交接的名稱 |
| --- | --- |
| 啟動或定時 | `invoice-match`、`restic`、`keyring`（包含心跳） |
| 已驗證請求或事件 | `recurring`、`stock-recurring`、`stock-price`、`webhook`、`audit-prune`、`reports` |
| 兩者都有 | `push` |

名稱以逗號分隔，忽略前後空白、空值和未知名稱，區分大小寫。可在儲存庫根目錄執行 `npm run test:go-jobs` 檢查選擇與還原行為。搭配專用測試資料庫執行 `npm run test:api-token-webhook` 與 `npm run test:admin-destructive-safety` 可驗證待送事件與稽核紀錄會保留。

## API 情境驗證（步驟 0.6）

從儲存庫根目錄執行。覆蓋檢查會用實際路由和 OpenAPI 建立清單。每個操作都要測成功、未登入與錯誤輸入，另為每個寫入操作驗證同帳本唯讀者的結果。已退役路由依既有合約回 410。公開查詢忽略無效參數時保留原回應，系統更新及舊版報表手動執行維持 501，無狀態 MCP 的 GET 和 DELETE 依現行合約回 405。Go CI 會執行情境單元測試及涵蓋率檢查。

```sh
node --test server/testdata/parity/coverage.test.mjs server/testdata/parity/database.test.mjs
node server/testdata/parity/coverage.mjs
```

清單有缺項就會列出操作與情境並以代碼 1 結束。開發中可用以下指令只跑已寫好的案例。需要本機 Docker、Go 和沒有正式環境設定的獨立工作樹。切勿載入真實憑證。先完成 `npm ci`，若原始碼有更動請重建 Next.js。

```sh
ENV_PATH="$(mktemp -d)/.env" npm run build
node server/testdata/parity/local.mjs --partial
```

每組情境使用獨立的測試站與資料庫，避免跨組依賴或觸發限流。開發時可用 `node server/testdata/parity/local.mjs --partial --only=investments` 單獨重跑投資組。指定單組必須加 `--partial`，完整驗收會逐組執行。

腳本為每組建立一次性 PostgreSQL 17 容器，產生擁有者、唯讀成員、管理員與一個共用帳本，從同一份樣本複製兩份獨立資料庫。兩個 Next.js 實例只在本機監聽，自動背景工作暫停。Go 比對器從標準輸入接收測試工作階段，逐筆檢查預期狀態、標頭、Cookie 屬性與回應內容，另外核對唯讀拒絕的稽核紀錄。離開時停止測試站及其專用容器。

兩站共用固定時鐘。64 個請求共 88 處時間欄位在劇本用 `timestamps` 列出，每一處都必須存在、符合毫秒整數或 ISO 時間格式，並與另一站的值和型別相同。舊的 `ignore` 欄位已移除，傳入比對器會被判為未知欄位。新路由若回傳不同時間，先核對測試時鐘與資料來源。

七種一般標頭會按順序比對同名標頭的全部值。`Set-Cookie` 另比對名稱、是否有值及屬性，保留路徑大小寫與到期時間，允許屬性及 Cookie 排列順序不同。錯誤訊息只列標頭名稱。JSON 數字在比對、檢查預期值與遮蔽憑證時保留原始精度。數字寫法不同時，以十進位比較數值，例如 `1.00` 與 `1e0` 相等，字串 `"1"` 與數字 `1` 不同。

匯出案例會解析 CSV 的 UTF-8、引號與欄位。帳戶、分類、交易、股票交易和股利另發一次 Excel 請求，解析工作表名稱、儲存格原始值與型別。報表只提供 CSV。兩站的同格式檔逐格核對，額外的 Excel 請求不重複計入操作覆蓋率。

公開 API 組使用由測試資料庫核發、權限範圍一致的兩組測試權杖。發票連線預載本機模擬的 MCP 回應，額外核對呼叫次數與順序。測試站的外部 fetch 若不符合模擬規則會被拒絕。邀請信由本機 SMTP 接收，不做轉寄。

發票驗收使用離線發票 AB00000042，總額 120 元，只有一個品項。兩站各用同一個人的 100 元和 20 元兩筆同日支出，固定建立時間，避免同額優先規則以外的排序受隨機 ID 影響。

- INV-01 在網頁和公開 API 核對兩筆候選。網頁先綁定 100 元，實付和品項淨額都是 100 元。傳入兩個交易 ID 的陣列會得到 400，重讀仍保留 100 元。公開 API 改綁另一筆，兩個金額都變成 20 元，再手動解除。
- INV-02 重綁 20 元的支出後改為 25 元，仍有綁定，但分攤變成 `pending`，品項淨額為空。重新確認後淨額是 25 元。將支出改成收入，或重新綁定第一筆支出再刪除，兩次都會解除綁定，原因是 `released`。候選清單最後為空。
- 逐庫確認剩下的是 25 元收入。PostgreSQL 外鍵在刪除交易後只清掉關聯 ID，保留最後確認的 `bound_amount = 100`，自動配對仍停用。HTTP 回應的實付和品項淨額都必須是空值。

其他測試組可用 `--partial --only=組名` 單獨執行。所有帳號、裝置和第三方回應都由測試程序建立，不需提供金鑰或真實帳號。

| 組名 | 額外核對項目 |
| --- | --- |
| `admin` | 本機信件、暫存憑證、固定時間與模擬 NTP。只清理測試庫的過期稽核資料 |
| `providers` | Google 和 Apple 的綁定與登入使用本機回應、一次性測試簽章與獨立的授權流程。另檢查兩名成員的登入紀錄 |
| `oauth` | 擁有者與唯讀者使用各自的授權碼與權杖，檢查 MCP 初始化事件及撤銷紀錄 |
| `identity` | 登入挑戰、裝置交接、推播與帳號移除。每個刪除路徑使用獨立測試帳號 |
| `recovery` | 兩名成員以各自的復原碼、Cookie 和新 Passkey 完成復原，檢查舊登入失效與新工作階段 |
| `passkeys` | 每位成員分別取得一次註冊挑戰及一次登入挑戰。臨時軟體驗證器簽章後由實際路由驗證，四個前置請求另計 |
| `setup` | 空白庫完成首次設定，另在已初始化的測試庫驗證唯讀成員無法重做設定。執行此組會依序建立兩對測試站 |
| `storage` | 每站只還原自己剛匯出的 ZIP 和 APB，檢查還原前副本與稽核紀錄。Restic 工作留在測試庫佇列，S3 由記憶體模擬 |
| `recognition` | 測試裝置的同意版本、個別授權與通知解析。收據使用內嵌測試圖，核對傳給本機辨識服務的位元組 |

## OpenAPI 回應驗證

Go CI 在兩個 Linux 架構上執行下方完整測試。比對器從專案根目錄讀取 `asset_openapi.yaml`。每次請求在比對動態欄位、遮蔽憑證及解析下載檔之前，先分別驗證兩站的原始回應。兩邊同樣回錯也會失敗。無效 JSON、空白 JSON、重複鍵與不符合型別的 `null` 都會被拒絕。

每個有本文的 2xx、4xx、5xx 回應都要為每種媒體類型宣告 schema。`TestResponseSchemas` 會逐一檢查。204 與 OAuth 撤銷成功的 200 應無本文，兩站的撤銷劇本都要求零位元組。OAuth 授權回傳 HTML，股票交易與股利清單依查詢參數回傳陣列或分頁物件。邀請回應與復原碼狀態只允許指定欄位。

一般錯誤要求字串 `error`。公開 API 的錯誤通常另有 `code`，全站限流可能先回傳只有 `error` 的 429。App 通知辨識的路由錯誤只回傳 `code`。驗證器會區分通知辨識的 `limited` 與全站限流，並檢查復原碼重新驗證、發票服務與交易備註衝突的回應。

在 `server/` 執行 `go test -count=1 ./cmd/parity ./internal/parity` 可單獨重跑。`TestResponseVariants` 涵蓋合法分支、遺漏欄位、型別錯誤和多餘憑證等反例。結構檢查只涵蓋規格列出的狀態和欄位，實際請求另由雙站比對及劇本的 `expect` 檢查。目前兩站都執行 Next.js。Go 路由啟用後，另一站才會交由 Go 回應。

兩站各有 1,278 個基本情境。另送 5 次 Excel 匯出、6 次 Passkey 挑戰、6 次登入或綁定準備、5 次邊界請求、5 次 STK-04 請求、4 次 IMP-01 CSV 對帳匯入、6 次 OFX 對帳匯入、4 次 IMP-02／03 交易匯入和 13 次 INV-01／02 發票驗證，共 1,332 次。邊界請求使用合成資料，包含一個查無代號的台股報價，以及一般登入和 API Token 各自送出 65,536 與 65,537 位元組的發票編輯請求。前者應進入欄位驗證並回傳 400，後者應在讀取本文時回傳 413。STK-04 建立一筆買進和一筆賣出，驗證單筆與混合批次都拒絕刪除必要買進，再驗證兩筆一起刪除成功。這些請求不增加基本情境的覆蓋數。

每組通過時會列出 `OpenAPI responses validated`，筆數須為單站請求數的兩倍。發現違規時只列站別、情境、狀態碼和規格位置，不輸出 URL、請求或回應內容。比對器以代碼 3 通知測試程式，後者仍會完成資料庫和後續組別的檢查，整體以非零代碼結束。

## PostgreSQL 雙站比對（步驟 0.7）

在上述獨立工作樹執行完整驗收，省略 `--partial` 與 `--only`。

```sh
node server/testdata/parity/local.mjs
```

每組都從同一份合成資料複製兩個 PostgreSQL 測試庫。啟動兩個 Node 站之前，先用唯讀交易確認原始內容完全一致。請求結束後，再讀一次所有使用者資料表，依主鍵比較欄位型別、資料筆數和每個值。複合主鍵依宣告順序排列。沒有主鍵的表按所有欄位排序，保留重複列。SQL NULL、空字串、精確小數和大整數分開比對。

測試站共用固定時間，各自產生真實的 UUID，由測試程式在記憶體中建立對照。一次性資料必須能對回該站的登入 Cookie、HTTP 回應、測試驗證器或本機邀請信。對照方式見 [PARITY.md](PARITY.md)。

每對測試庫都應有一行 `DB-OK`。任一組出現 `DB-DIFF` 時仍會收集後續各組差異，最後以非零狀態結束。診斷只列出表名、欄位及筆數，不列資料內容。HTTP 或環境失敗會立即中止。局部測試只用於定位問題。
