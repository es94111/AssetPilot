# AssetPilot Go 伺服器

所有 API、自動工作、登入檢查與網頁都由這裡處理。網頁是 `npm run build` 匯出的靜態檔，正式環境沒有 Node。

改寫前的 Node 伺服器已經從這個版本移除，最後一版固定成「參考版本」，只用來核對 Go 的行為。

## Node 參考版本

參考版本是 `node-reference` 標記指向的提交，也就是最後一個含 Node 伺服器的版本。標準答案、對照測試和雙站比對都執行它的程式：

```text
server/testdata/*.mjs（現在的測試程式）
        │ 匯入 ../../lib/…、../../app/…、next/server、pg …
        ▼ reference-hooks.mjs 換成參考版本的檔案與套件
.node-reference/（git worktree，自己的 node_modules）
```

在儲存庫根目錄用 Node 24 準備一次，重複執行不會重做：

```sh
node tools/node-reference.mjs            # 取得程式並安裝套件
node tools/node-reference.mjs --build    # 另外建置 Next.js，雙站比對需要
```

| 環境變數 | 用途 |
| --- | --- |
| `NODE_REFERENCE_DIR` | 參考版本的完整路徑，預設是儲存庫根目錄的 `.node-reference`。好幾個工作樹可以共用一份 |
| `NODE_REFERENCE_BIN` | Node 24 的執行檔，預設是 `PATH` 裡的 `node`。建置網頁用的是 Node 26，參考版本不能用它執行，因為需要已經移除的 `--experimental-transform-types` |

沒有準備好時，需要它的測試會失敗並說明怎麼取得，不會略過。Go 測試用 `internal/noderef` 執行：`noderef.Command(t, ctx, "stock-files.mjs")` 對應 `testdata/stock-files.mjs`，`noderef.Dir(t)` 是資料夾，給要讀 Node 原始碼的測試使用。

### Go 刻意改變行為時

參考版本不再更新，標記也不移動。Go 修正錯誤或改變規則之後，和參考版本不同是預期的，照下列方式處理，讓其他案例仍受保護：

1. 先確認差異是刻意的，並在 [PARITY.md](PARITY.md) 的差異紀錄加一列，寫明原因與決定的人。
2. **標準答案。** 不改 `testdata/reference.json` 與 `testdata/cases/*.json`，那是參考版本的輸出。在 Go 測試裡只把受影響的案例換成新的期望值，條件寫得越窄越好，並註明日期、原因與 PARITY.md 的項目。例如 `if c.Fee == "" { want = 計算後的手續費 } // 2027-01-05 起留白會自動計算，見 PARITY.md`。
3. **直接執行 Node 的對照測試。** 同樣在 Go 測試裡換掉受影響的那幾筆，並另外寫一個只測新行為的測試。
4. **雙站比對。** 在該請求的劇本標出刻意不同的欄位，寫法見 `testdata/parity` 現有的例子。兩站的值仍都要檢查，不能整筆略過。Go 新增的欄位列在 `added`，只放行 Node 沒有、Go 有的情況，例如 `scenarios.mjs` 的 `dayChange`。刻意改變算法的金額列在 `changed`，兩邊都要是數字。
5. 整組都不再有意義時才刪除案例，並在提交訊息說明由哪個 Go 測試接手。

新功能沒有參考答案，直接寫 Go 測試。要補測舊行為時，仍可新增 `testdata/cases/<群組>.mjs`，答案由參考版本產生。

## 本機驗證

在沒有正式 `.env` 的工作目錄安裝 Node 24、Go 1.27.5 和 PostgreSQL 17，並準備好上面的參考版本。使用獨立的測試資料庫與限於該庫的帳號。測試只讀取 `TEST_DATABASE_URL`，拒絕未設定、帶有查詢參數或名稱不以 `_test`、`_e2e` 結尾的連線。每個案例使用自己的 schema，結束時只清除自己建立的 schema。

PostgreSQL 的 `max_connections` 至少要 300，預設的 100 會讓平行執行的套件用光連線。CI 的設定在 `.github/scripts/start-test-postgres.sh`。

在儲存庫根目錄執行下列指令。範例使用本機測試用的帳號與連接埠。

```sh
node tools/node-reference.mjs
cd server
export TEST_DATABASE_URL=postgresql://assetpilot:assetpilot@127.0.0.1:55432/go_test
node testdata/gen.mjs ../.node-reference testdata/golden
node testdata/compare-golden.mjs testdata/golden
go mod verify
go mod tidy -diff
go vet ./...
go test -race -count=1 -v ./...
go test -race -count=10 ./internal/store
```

標準答案由 Node 產生。JWT 和 Passkey 使用合成資料，每次重建，檔案留在本機。Go 簽發的測試 JWT 經標準輸入交給 Node 驗證。靜態頁面測試預設使用記憶體中的檔案，可用 `TEST_NEXT_OUT` 指向 Next.js 匯出目錄。

CI 在原生 Linux amd64 與 arm64 執行，另跑 `golangci-lint` 與 `govulncheck`。變更 Go 程式時要重跑比對。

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
| `TestNoOversell` | 成功賣出的總股數超過原有的 1,000 股 | 只賣出 1 筆 1,000 股，庫存為 0 |
| `TestConcurrentStockDeletion` | 已買 20 股、賣 19 股，同時刪除不同買進紀錄後持股為負 | 只刪除 1 筆 1 股的買進，剩餘 19 股買進與 19 股賣出，持股為 0 |

持股測試另核對資料庫賣出筆數和剩餘股數，使用簡化的資料表。固定收支入帳的併發測試在 `internal/recurring/contend_test.go`，使用正式的資料表與路由。

要重現較慢的初次連線，可在一次性 PostgreSQL 17 測試容器的啟動參數加入 `-c pre_auth_delay=6`，在 `server/` 以該庫的 `TEST_DATABASE_URL` 執行 `go test -race -count=1 -v -run '^TestNoOversell$/^locked$' ./internal/store`。應先印出 `ready: 20 PostgreSQL backends` 再通過。只在拋棄式測試容器使用這個延遲參數。

### STK-04 股票交易刪除

單筆和批次刪除共用同一規則。在交易內鎖定帳本擁有者，取出屬於該擁有者的目標紀錄，先保護合成交易和必要的當沖買進。排除整批目標後，讓 PostgreSQL 以 `NUMERIC` 逐檔、逐日加總買賣，再按日期累計。當日內的買賣可相抵，往後的補買不能抵銷先前的短缺。只要有一天持股為負，整批回 400，指出最早發生的日期，所有紀錄保留。一起刪除相互抵銷的買賣，若剩餘持股合法就會成功。

在隔離的 PostgreSQL 測試庫設定好 `DATABASE_URL` 與 `TEST_DATABASE_URL` 後，於專案根目錄執行下列指令。

```sh
cd server && go test -race -count=1 -v -run StockDeletion ./internal/store
```

Node 的三項 STK-04 測試對應 Go 的 `TestStockDeletion`，當沖和股利合成交易保護對應 `TestStockDeletionProtections`。其他會改變持股的寫入也使用相同的股票擁有者鎖。

## 共用基礎

所有 API 都建立在下列套件上。領域套件不自己檢查登入、不直接寫回應，也不直接讀環境變數或系統時間。

| 套件 | 用途 |
| --- | --- |
| `core` | `Deps` 放資料庫、時間、環境變數、對外連線、金鑰環、登入、帳本、稽核、權限入口與背景工作。好幾個群組要共用同一份快取或狀態時用 `core.Shared`，不必修改 `Deps` |
| `app` | 依設定組裝以上元件，主程式與整合測試共用 |
| `rates`、`usersettings` | 匯率與台幣換算、個人幣別設定 |
| `access` | `User`、`LedgerWrite`、`Admin`、`SuperAdmin` 四種入口，對應 Node 的 `requireAuth`、`withLedgerWriteAudit`、`requireAdmin`、`requireSuperAdmin` |
| `httpapi` | 處理函式回傳 `Response`。要拒絕請求時回傳 `Reject(狀態碼, 文字)` |
| `store`、`dbq` | 交易、鎖，以及由 `db/queries/*.sql` 產生的查詢 |
| `routes` | 每個群組用自己的檔案登記路由 |
| `tasks` | 回應送出後才做的工作，關機時會等它們完成 |
| `testdb` | 每個測試複製一個獨立資料庫，結構與 Node 的 `initDB()` 相同 |

身分有兩個 ID。`OwnerID` 是資料擁有者，查詢、寫入和上鎖都用它。`ActorID` 是實際登入的人，稽核與通知用它。共用帳本裡兩者不同，用錯會讀到別人的資料，或把稽核記到帳本上。

```go
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("accounts", "POST /api/accounts", d.Access.LedgerWrite(h.create))
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody) // 照 Node 原本的順序檢查輸入
	var account Account
	err := h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "accounts", id.OwnerID); err != nil {
			return err
		}
		// 上鎖後才讀資料。不符條件就回傳 Reject，交易會先還原，再送出原本的狀態碼與文字。
		var err error
		account, err = createAccount(r.Context(), tx, id.OwnerID, body, h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusCreated, account)
}
```

`LedgerWrite` 會先寫完帳本稽核再送出回應。狀態碼小於 400 記為成功，其餘記為失敗。

併發測試用 `testdb.NewSize(t, testdb.Workers)` 建立資料庫，先呼叫 `testdb.Warm` 開滿 20 條連線，再用 `testdb.Together` 同時送出。仍要保留不上鎖就會出錯的對照組。

`db/schema.sql` 與 `db/seed.sql` 由 Node 的 `initDB()` 在空的 PostgreSQL 17 建立後匯出，不要手改。新增查詢時寫在 `db/queries/<群組>.sql`，查詢名稱以群組開頭，再執行 `sqlc generate`（v1.31.1）。`NUMERIC` 欄位讀成 `float64`，和 Node 相同。需要精確小數時在 SQL 轉成 `text`，再用 `money` 計算。

### 資料庫連線與結構檢查

正式程式用 `store.Connect` 開連線池，需要專用連線的備份和長時間的鎖用 `store.OpenDirect`。資料庫連不上、連線中斷或等不到可用連線時，`store.IsUnavailable` 為真，`httpapi.Settle` 會回 503 `DATABASE_UNAVAILABLE`。

`(*Store).VerifySchema` 在執行時拿資料庫和 `db/schema.fingerprint` 比對，只讀不改。從舊版升級上來的資料庫和全新的有 42 項固定差異，列在 `db/schema.upgraded`。缺少或定義不同會讓啟動檢查不通過，並列出名稱。部署者自己多加的限制和觸發器只寫警告。

在 `server/` 執行下列指令。兩者都只用 `TEST_DATABASE_URL` 指定的測試伺服器，會自行建立並刪除拋棄式資料庫。

```sh
go run ./cmd/schema fingerprint > db/schema.fingerprint
go run ./cmd/schema drift
```

`drift` 執行參考版本的 `initDB()`，逐項比對資料表、欄位與順序、索引、限制、觸發器、函式及預設資料，有差異就失敗。CI 會執行 `drift` 和 `sqlc diff`，`TestFingerprintIsCurrent` 則檢查指紋有沒有跟上 `schema.sql`。

## 標準答案的版本管理

早期的 34 組記在 `testdata/reference.json`，之後每個群組各有自己的 `testdata/cases/<群組>.mjs` 與同名的 `.json`，平行開發時不會改到同一個檔案。摘要記錄筆數與 SHA-256，每組至少 2,000 筆，原始測資重跑時由 Node 產生。新產生的檔案若有缺漏、額外檔案或內容不同，比對指令會失敗。JWT、Passkey、加密資料每次都重新簽發或加密，摘要只比較固定輸入和驗證結果。CSV 和 Big5 OFX 測試先以指定編碼解碼檔案，再呼叫現有解析器。

新增一組：

1. 寫 `testdata/cases/<群組>.mjs`，用 `cases-kit.mjs` 的工具產生輸入，答案一律呼叫參考版本的函式取得。範例見 `cases/shared.mjs`。
2. 產生測資並寫下摘要：`node testdata/gen.mjs ../.node-reference testdata/golden`，再執行 `node testdata/compare-golden.mjs --record testdata/golden <群組>`。
3. Go 測試用 `golden.Load[T](t, "名稱")` 逐筆核對。

只有在確認參考行為或測試案例刻意改變後，才重建既有的摘要，並在 PR 說明差異。CI 只讀取已提交的摘要。完整驗收需在同一版本重建所有檔案並通過兩種 Linux 架構的測試。

### 設定、時區、金額與紀錄

`testdata/foundation.mjs` 產生九組：`time-zone`、`calendar`、`iso-time`、`currency`、`ledger-amount`、`origin`、`go-jobs`、`sentry-config`、`sentry-scrub`。

- `config.Load(log)` 依序讀取環境變數、`ENV_PATH` 檔案與 `<ENV_PATH>.generated-secrets`，只讀不寫。缺少必要金鑰時最多等 Node 30 秒。階段 7 移除 Node 後，改用 `config.LoadWith(log, config.Options{GenerateSecrets: true})` 自行產生。
- `usertime` 的函式都要傳入目前時間。時區資料以主機為優先，沒有時才用 Go 內嵌的版本。各國會修改規則，內嵌版本可能較舊，映像仍應包含最新的 `tzdata`。Go 升級後若時區名稱有增減，`TestZoneListMatchesGo` 會失敗，請更新 `internal/usertime/zones.txt`。
- `obs.NewLogger(env, w)` 會遮蔽每個欄位與錯誤訊息。一次性初始化憑證這類必須讓人看到的內容，不能經由它輸出。
- `userdefaults` 的測試在同一個測試庫執行現行 Node 程式，再逐欄比較兩邊寫入的資料。

```sh
go test -race -count=1 ./internal/config ./internal/usertime ./internal/money ./internal/obs ./internal/userdefaults ./internal/golden
```

### 金鑰環、照片與備份

`crypto.json` 只含合成資料。用途金鑰、照片、備份檔和密語規則各 500 筆。Go 逐筆讀取 Node 的輸出，核對解開後的位元組、文字或判定，並驗證每一筆用途金鑰換成其他識別碼後都被拒絕。反向測試由 Go 產生一組測資，透過標準輸入交給 `testdata/verify-go-archive.mjs`，讓現行 Node 函式讀回。請從完整的專案工作樹執行，這項測試會載入根目錄的 `lib` 及 `tests/setup`。

```sh
cd server
go test -race -count=1 -v -run 'Crypto|Archive|Snapshot|Passphrase|PurposeKey|Photo' ./internal/keyring ./internal/backup ./internal/golden
```

照片保留 APX1 格式。APB1 備份以整個檔頭作附加驗證資料。同一次 `withNewBackupArchive` 產生的 500 份備份使用相同的 salt，每份各自驗證。Go 只在這次呼叫內共用衍生金鑰。任一份截斷或混入不同快照就整批失敗。密語按 Unicode 碼點計算最少 16 個字元，UTF-8 最多 1,024 個位元組。測試不執行 SQL，不接觸正式金鑰或備份。

### Passkey 註冊與登入

`passkey-register.json` 由 Node 的 `verifyPasskeyRegistration` 產生 2,000 筆。Go 核對一般註冊 224 筆與同步裝置 222 筆，逐筆驗證識別碼、公鑰原文、演算法、傳輸方式及初始計數器。其餘 1,554 筆分成七種拒絕原因，涵蓋缺少使用者驗證、網站識別碼不同、來源不同、跨站、操作類型錯誤、挑戰碼不同與未知演算法。拒絕時不可回傳憑證。

在 `server` 執行下列指令。同時檢查 2,030 筆登入資料與本機模擬裝置。模擬裝置完成 ES256 註冊後，以另一組挑戰碼登入，驗證剛登記的公鑰和計數器由 0 增至 1。

```sh
go test -race -count=1 -v -run 'Passkey|Registration' ./internal/passkey ./internal/golden ./internal/parity
```

註冊沿用瀏覽器回傳的 SPKI 公鑰。樣本涵蓋 ES256、RS256 與 EdDSA，現行前端與登入測試只使用前兩者。這組測試不驗證裝置憑證鏈。接入路由前仍須從伺服器設定取得信任來源，驗證一次性挑戰碼、雙站資料庫寫入與真機登入。

### 儲蓄目標、熱力圖與儀表板分類

這三組各保留原有的 2,000 筆資料。新增案例由現有 TypeScript 函式產生，執行比對與更新摘要時都會先跑 [邊界檢查](testdata/check-reports.mjs)。

- `savings-goal.json` 增加 17 筆。目標 100 元、已存 99.999 元時，顯示進度為 100%，但原始金額仍低於目標，`achieved` 為 `false`。另測跨年、閏日、到期當天、逾期、負餘額及預計達成日。預估日最晚可到 `9999-12-31`，超過時回傳 `null`，仍計算缺口和每天所需金額。Go 的 `TestSavingsGoalProgress` 逐筆比對 13 個欄位，含日期為 `null` 的情況。
- `heatmap.json` 增加 9 筆。整個閏年的每個日期都要正確對應星期，週日為第一欄。零元紀錄的色階為 1，無紀錄為 0。最高額相同時保留較早日期，月份標籤要避開過近的前一個標籤。
- `dashboard.json` 增加 11 筆。相同分類的 0.1 與 0.2 合計為 0.3。父分類依合計金額排序，子分類金額相同時保留首次出現的順序，直接記在父分類的支出排在該組最後。另測空白分類、同名不同 ID，以及數字與字串 ID 的合併。

產生標準答案後，在 `server/` 執行以下指令，核對這三組共 6,037 筆。比對時忽略 JSON 物件欄位順序，保留每一格的內容、陣列順序和欄位型別。這些測試驗證純計算，未涵蓋路由或資料庫查詢。

```bash
go test -race -count=1 ./internal/accounts ./internal/reports
go test -race -count=1 -v -run '^Test(SavingsGoalProgress|Heatmap|DashboardCategories)$' ./internal/golden
```

### 中文名稱及同分分類建議

`collate.json` 保留原有 2,000 筆。每筆都有表情符號和數字尾碼，無法單獨看出中文與英文混排的差異。新增 12 筆 `zh-Hant` 案例，分開測純中文、異體字、中英混排、符號、空字串、數字、全半形、重名、兩種重音字元順序、前三名與標點。每筆都以同一天、同一筆摘要各命中每個分類一次，呼叫現行 `suggestCategories` 記錄同分時入選的分類 ID。更新摘要前也會執行 [排序檢查](testdata/check-collate.mjs)。

在 `server/` 依上方設定隔離測試庫後，執行 `go test -race -count=1 -v -run '^TestNodeCollation$' ./internal/store`。測試庫須支援 UTF-8 和 ICU，CI 使用的 PostgreSQL 17 映像提供四種語系。每個語系用一次查詢取得名稱的排序順位。先以 NFC 統一字元表示方式，保留原文作為查詢鍵。Go 穩定排序會保留同順位的輸入順序。分類名稱原文完全相同時才以 ID 決定先後，最後取指定筆數。

這個測試只驗證排序和同分時的截取結果。分類評分、資訊看板的前置排序條件及正式查詢仍待移植。更換 ICU 或 Node 版本時須重跑全部案例。

### TXN-01 台幣換算

交易新增與編輯會先把原幣金額捨入到小數第二位，再呼叫 `computeTwdAmount`。金額測試直接以 Node 寫出的十進位數字文字餵給 Go，避免把 12.5 截成整數。匯率為 `null` 時用 1，明確給 0 時用 0。空字串在轉為十進位數字時就要拒絕。

`twd.json` 保留原本 20,000 筆，另以現行 Node 函式產生 [14 筆邊界案例](testdata/check-twd.mjs)。例如 0.29 乘以 50 得到 14.5，台幣結果為 15。金額為 −0.29 時結果為 −15。先加費用再捨入，−0.5 加 1 後結果為 1。負值、零匯率和無效輸入只用來核對函式行為，交易 API 的輸入限制與手續費連結需分開驗證。

在 `server/` 產生標準答案後執行 `go test -race -count=1 -v -run '^TestToTWD$' ./internal/golden`。

### STK-01 先進先出成本

`fifo.json` 以現行 `calcFifoLots` 重算 2,016 組。原有 2,000 組交易順序和舊欄位的值都保留。賣出明細改用具名欄位，另記錄原交易在輸入陣列中的位置、扣掉手續費和稅之後的淨收入，以及單筆已實現損益。未售批次逐一保留股數、買入單價及未分攤的手續費。用十進位字串比對，沒有先按顯示位數捨入。

[16 組邊界案例](testdata/check-fifo.mjs) 包含空清單、部分賣出、清倉再買、小數股、零成本配股、股利再投資、極小股數、大額交易與重複賣出。兩筆賣出分別賺 7 和賠 7 時，即使淨損益為 0，仍須逐筆相符。交易順序由呼叫端提供。這裡只驗證成本計算，買賣前的持股檢查仍由交易流程負責。

在 `server/` 完成上述 Node 產生及摘要比對後，執行以下指令檢查每筆賣出和剩餘批次。

```sh
go test -race -count=1 -v -run '^TestFIFO(SaleDetails)?$' ./internal/golden ./internal/stocks
```

### STK-02 股票手續費與交易稅

`fees-tax.json` 保留原有的 2,000 筆，再加 20 筆具名案例。所有答案都用現行的 `calcStockFeeForTrade` 和 `calcStockTaxForTrade` 計算。合成設定刻意區分股票、ETF 與權證的賣出稅率，另指定整股、零股最低手續費和最低稅額。數值只用於檢查程式行為。

- 同一筆模擬交易分別代入當沖日期範圍的首尾兩天與前後一天、閏日、無效的 2 月 29 日及空日期。另核對一般賣出、ETF、權證與美股。
- 股數及單價保留原始字串。999 股和 1,000 股各用相同單價測最低手續費。零以下和空單價不套用最低金額，極小正數仍須套用。
- 將最低稅額設為零時，單股價格 `666.6666666666666` 與 `666.6666666666667` 的模擬稅額分別為 0 和 1。手續費則用 `2999.9999999999999` 和 `3000` 驗證無條件捨去後的 2 和 3。

`testdata/check-fees-tax.mjs` 在比對及更新摘要前檢查 20 筆具名案例是否唯一、輸入和小數字串是否完整，以及兩種金額是否符合手算值。Go 的 `TestStockTradeCosts` 再將全部 2,020 筆的股數、單價、費率及折扣直接讀成十進位數，逐筆核對手續費與賣出稅額。即使答案為 0，缺少任一欄也會失敗。

`stocks.CalcTradeCosts` 只計算金額。買進只採用手續費，交易流程仍須另外檢查庫存與當沖資格。產生標準答案後，在 `server` 目錄執行以下測試。

```sh
go test -race -count=1 -v -run '^Test(StockTradeCosts|TradeCosts(Errors)?|Coerce)$' ./internal/golden ./internal/stocks
```

### 發票分攤與信用卡還款

兩組都保留原有 2,000 筆，新增答案由現行 Node 函式產生。一般比對和執行 `--record` 時，`testdata/check-allocations.mjs` 都會檢查以下案例的輸入和結果。漏掉或重複同名案例也會失敗。

- `invoice-allocation.json` 追加 12 筆。扣除明細折扣後的小計以四捨五入判斷是否足額。發票總額 10 元時，9.5 元足額，9.49999999999999999999 元仍不足。另驗證空白欄位、無品項、非正權重、極小權重和等餘數的分配順序。
- `repayment.json` 追加 15 筆。沿用 [網頁與行動端共用的 10 組案例](../shared/repayment-allocation/cases.json)，逐張核對卡片順序及金額。另測最大安全整數付款、兩張卡的欠款僅差 1 元，以及零、負數、小數欠款都會遭拒。修改共用案例也會觸發伺服器 CI。

同樣把 9,007,199,254,740,991 元分成兩份，兩個演算法處理多出的一元時順序不同。發票的兩個等權重品項由第一項多拿一元。兩張同額欠款的卡先各自四捨五入，再從第一張扣回多算的一元。

Go 的 `accounts.AllocateRepayment` 按呼叫端提供的卡片順序分配，用整數計算欠款總和、乘積及餘數。每卡保底一元後，按分配額由大到小穩定排序一次，依序扣回差額。`invoices.AllocateInvoiceAmounts` 用 48 位有效數字計算權重和餘額。無折扣時傳入 `"0"`，小計留白視為零。後續仍須驗證資料庫讀寫與發票配對。

產生標準答案後，在 `server/` 執行以下指令。兩組合計 4,027 筆，包含 8 筆須拒絕且不可產生任何還款分配的輸入。

```sh
go test -race -count=1 -v -run 'Repayment|Invoice|ProportionalHalfUp' ./internal/accounts ./internal/invoices ./internal/money ./internal/golden
```

### 美西時區和固定收支

`user-time.json` 原有 2,000 筆、七個時區。另以 Node 的 `__setNowMs` 固定洛杉磯時間，為閏日結束、五月一日、元旦和兩次夏令時間切換各增加兩筆。每次比較切換前 1 毫秒與當下的日期、月份、星期及時分。重建摘要和一般比對都會先執行 `testdata/check-user-time.mjs`。

Go 測試將每筆 UTC 毫秒轉到指定的 IANA 時區，核對 `todayInUserTz`、`monthInUserTz` 和 `partsInTz` 的結果。以時區和 UTC 毫秒檢查重複，保留夏令時間結束時兩個時刻顯示相同鐘點的情況。測試內含備用時區資料。產生標準答案後，可在 `server` 目錄指定另一個主機時區重跑。

```sh
TZ=Pacific/Honolulu go test -race -count=1 -v -run '^TestUserTime$' ./internal/golden
```

建置後執行 `node server/testdata/parity/local.mjs --partial --only=core`。這組測試會在同一個臨時 PostgreSQL 17 容器另建 `parity_recurring_test`。它有自己的程式、測試帳號、時鐘與資料。啟動器只把本機測試庫傳給子程序，自動排程暫停，主動呼叫 Node 路由函式並查驗資料表。測試失敗會中止整組驗收。

| 案例 | 資料庫和路由預期結果 |
| --- | --- |
| REC-02 | 2025-10-30 首次入帳後以 PATCH 停用。至隔年四月底仍只有一筆，重新啟用補登六筆。跨過二月後沿用每月 28 日。重跑新增零筆 |
| REC-03 | 到期前透過 DELETE 移除其中一個測試帳戶，保留另一個。到期時連跑兩次沒有交易，`needs_attention` 為 1，`last_generated` 仍為空 |
| REC-04 | 洛杉磯 2026-05-01 午夜前 1 毫秒、午夜及立即重跑，POST 回報新增筆數依序為 0、1、0。入帳日與排程日都是 5 月 1 日 |

這三組是目前 Node 的參考行為，未計入雙站 HTTP 請求總數。Go 接手時區與固定收支時，須重跑相同時點、路由和資料庫檢查。

### IMP-01 銀行 CSV 對帳檔

`csv.json` 保留原本 2,000 筆，另加 13 個具名案例。每筆包含原始位元組的 Base64、編碼與欄位設定。測試用指定編碼解碼，保留 UTF-8 BOM 交給現行 Node 解析器處理。結果來自 `parseReconciliationCsv`。整檔無法解析時保留錯誤文字，單列壞掉時則保留可用列與錯誤列號。比對和重建摘要都會執行 `testdata/check-csv.mjs`，涵蓋借貸分欄、空檔、略過全部資料、缺欄、錯誤設定及超過 20,000 筆上限。

Go 的 `imports.ParseReconciliationCSV` 回傳欄位設定、標題、交易、錯誤列和缺少欄位。沒有來源識別碼時，依 Node 的 `toFixed(2)` 產生識別碼，其中 0.125 顯示為 0.13，1.005 顯示為 1.00。摘要、帳號、來源或推導的交易識別碼分別限制在 500、64、128 個 UTF-16 單位。若上限落在一對代理字元中間，整個字元都不納入。

產生標準答案後，在 `server/` 執行以下測試。檔案解碼屬於測試步驟，API 仍接收文字。資料庫寫入和整批拒絕須另跑雙站測試。

```sh
go test -race -count=1 -v -run 'CSV|StatementDecoding' ./internal/imports ./internal/golden
```

`investments` 測試組沿用其中四份檔案。和目前的對帳 API 一樣，請求的 `content` 是解碼後的文字。Big5 位元組在送出 JSON 前轉為中文。兩個站各自核對回應，再查詢各自的 PostgreSQL 測試庫。

| 檔案 | 預期 |
| --- | --- |
| UTF-8 BOM、10,000 筆、摘要含逗號 | 200，逐列核對原始列號、日期、借貸方向、金額與摘要 |
| 同一份檔案再加一列只有日期的資料 | 400，指出第 10,002 列金額空白，前 10,000 筆也不寫入 |
| 標題只有日期 | 400，列出缺少金額和摘要，不建立對帳紀錄 |
| Big5、會計括號負數與小數 | 200，兩筆摘要均為「中文」，支出 1,234.5、收入 0.5 |

在專案根目錄完成 `npm run build` 後，用 `node server/testdata/parity/local.mjs --partial --only=investments` 單跑。完整驗收仍需執行全部組別。Go 匯入模組接手時，需用同一份標準答案逐筆比對，再驗證兩站的寫入結果。

### OFX 銀行、信用卡和投資對帳檔

`ofx.json` 沿用原本 2,000 筆並追加 12 筆具名案例。標準答案都由現行的 `parseOfx` 計算。Big5 案例保留原始位元組與解碼後文字，對帳 API 收到的是文字。比對及重建摘要前，`testdata/check-ofx.mjs` 會檢查下列六種對帳檔，另驗證極小與極大金額、空檔、缺少根節點、20,000 筆全收、20,001 筆拒絕及 UTF-16 截字邊界。

在 `server` 目錄執行下列指令。Go 的 `ParseOFX` 先解析 1.x 省略結尾的標籤或 2.x XML，再按銀行、信用卡、券商分組。比對器核對帳戶順序、所有交易欄位、略過的投資類型與錯誤文字。預期 158 份拒絕，其餘共 20,941 筆交易。無效日期與金額逐列略過，超過兩萬筆有效交易則整份拒絕。

```sh
go test -race -count=1 -v -run 'OFX|CSV|StatementDecoding' ./internal/imports ./internal/golden
```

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

比對與重建摘要都會執行 `testdata/check-performance.mjs`，檢查下列情境。Go 的 `internal/stocks/performance` 核對 12,391 筆逐日估值、6,156 個趨勢點及每份報表的摘要、TWR、XIRR、缺價和匯率欄位。這組測試範圍限於標準答案中的欄位，指數比較、完整路由與匯出留待投資模組接手時再驗。

在 `server` 目錄執行下列指令。運算保留 34 位有效數字，顯示金額與報酬率時各取兩位與八位小數，恰好一半時取偶數。年化報酬率沿用 Node 的 365 天基準，連求解次數也要一致。

```sh
go test -race -count=1 -v -run 'Performance|Valuation|CashFlows|XIRR|MissingPrices' ./internal/stocks/performance ./internal/golden
```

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

從儲存庫根目錄執行。覆蓋檢查會用參考版本的路由和現在的 OpenAPI 建立清單。每個操作都要測成功、未登入與錯誤輸入，另為每個寫入操作驗證同帳本唯讀者的結果。已退役路由依既有合約回 410。公開查詢忽略無效參數時保留原回應，系統更新及舊版報表手動執行維持 501，無狀態 MCP 的 GET 和 DELETE 依現行合約回 405。Go CI 會執行情境單元測試及涵蓋率檢查。

```sh
node --import ./server/testdata/reference-hooks.mjs --test server/testdata/parity/coverage.test.mjs server/testdata/parity/database.test.mjs
node server/testdata/parity/coverage.mjs
```

清單有缺項就會列出操作與情境並以代碼 1 結束。開發中可用以下指令只跑已寫好的案例。需要本機 Docker、Go 和沒有正式環境設定的獨立工作樹。切勿載入真實憑證。

```sh
node tools/node-reference.mjs --build
node server/testdata/parity/local.mjs --go=all --partial
```

每組情境使用獨立的測試站與資料庫，避免跨組依賴或觸發限流。開發時可用 `node server/testdata/parity/local.mjs --partial --only=investments` 單獨重跑投資組。指定單組必須加 `--partial`，完整驗收會逐組執行。

腳本為每組建立一次性 PostgreSQL 17 容器，產生擁有者、唯讀成員、管理員與一個共用帳本，從同一份樣本複製兩份獨立資料庫。兩個 Next.js 實例只在本機監聽，自動背景工作暫停。Go 比對器從標準輸入接收測試工作階段，逐筆檢查預期狀態、標頭、Cookie 屬性與回應內容，另外核對唯讀拒絕的稽核紀錄。離開時停止測試站及其專用容器。

兩站共用固定時鐘。101 個請求共 145 處時間欄位在劇本用 `timestamps` 列出，每一處都必須存在、符合毫秒整數或 ISO 時間格式，並與另一站的值和型別相同。只放行兩種時間差：手續費固定比主交易晚一毫秒（`settleFees`、`feeDelay`），股利連帶的合成買進依序各晚一毫秒（`settleDividendBuys`）。這樣清單和先進先出的順序才不會隨機。舊的 `ignore` 欄位已移除，傳入比對器會被判為未知欄位。新路由若回傳不同時間，先核對測試時鐘與資料來源。

七種一般標頭會按順序比對同名標頭的全部值。`Set-Cookie` 另比對名稱、是否有值及屬性，保留路徑大小寫與到期時間，允許屬性及 Cookie 排列順序不同。錯誤訊息只列標頭名稱。JSON 數字在比對、檢查預期值與遮蔽憑證時保留原始精度。數字寫法不同時，以十進位比較數值，例如 `1.00` 與 `1e0` 相等，字串 `"1"` 與數字 `1` 不同。

匯出案例會解析 CSV 的 UTF-8、引號與欄位。帳戶、分類、交易、股票交易和股利各測 CSV 與 Excel。收支報表只提供 CSV。兩站的同格式檔逐格核對，Excel 另比工作表名稱、儲存格型別、原始值與 Excelize 依格式算出的顯示值。日期退回序號、金額少顯示一位或不同數值捨入後相同，都能被發現。字型和 ZIP 封裝差異不影響比對。

股票績效用同一個共用帳本查詢 2026-01-12 至 2026-01-15 的台股。JSON、CSV、Excel 都要符合 10 股的期初市值 400 元、期末市值 440 元和總損益 40 元。匯出檔另核對日期、幣別與 0050 報酬率。每個測試庫須各有一筆 CSV 和一筆 Excel 成功稽核，各記錄 22 筆資料，不含標題列。額外請求不重複計入操作覆蓋率。

公開 API 組使用由測試資料庫核發、權限範圍一致的兩組測試權杖。發票連線預載本機模擬的 MCP 回應，額外核對呼叫次數與順序。測試站的外部 fetch 若不符合模擬規則會被拒絕。邀請信由本機 SMTP 接收，不做轉寄。

發票驗收使用離線發票 AB00000042，總額 120 元，只有一個品項。兩站各用同一個人的 100 元和 20 元兩筆同日支出，固定建立時間，避免同額優先規則以外的排序受隨機 ID 影響。

- INV-01 在網頁和公開 API 核對兩筆候選。網頁先綁定 100 元，實付和品項淨額都是 100 元。傳入兩個交易 ID 的陣列會得到 400，重讀仍保留 100 元。公開 API 改綁另一筆，兩個金額都變成 20 元，再手動解除。
- INV-02 重綁 20 元的支出後改為 25 元，仍有綁定，但分攤變成 `pending`，品項淨額為空。重新確認後淨額是 25 元。將支出改成收入，或重新綁定第一筆支出再刪除，兩次都會解除綁定，原因是 `released`。候選清單最後為空。
- 逐庫確認剩下的是 25 元收入。PostgreSQL 外鍵在刪除交易後只清掉關聯 ID，保留最後確認的 `bound_amount = 100`，自動配對仍停用。HTTP 回應的實付和品項淨額都必須是空值。

其他測試組可用 `--partial --only=組名` 單獨執行。所有帳號、裝置和第三方回應都由測試程序建立，不需提供金鑰或真實帳號。

| 組名 | 額外核對項目 |
| --- | --- |
| `admin` | 本機信件、暫存憑證、固定時間與模擬 NTP。只清理測試庫的過期稽核資料 |
| `providers` | Google 的綁定與登入使用本機回應與獨立的授權流程，Apple 登入確認回 410。另檢查兩名成員的登入紀錄 |
| `oauth` | 擁有者與唯讀者使用各自的授權碼與權杖，檢查 MCP 初始化事件及撤銷紀錄 |
| `identity` | 退役登入與 LINE 端點、登入挑戰、裝置交接、推播與帳號移除。每個刪除路徑使用獨立測試帳號 |
| `recovery` | 兩名成員以各自的復原碼、Cookie 和新 Passkey 完成復原，檢查舊登入失效與新工作階段 |
| `passkeys` | 每位成員分別取得一次註冊挑戰及一次登入挑戰。臨時軟體驗證器簽章後由實際路由驗證，四個前置請求另計 |
| `setup` | 空白庫完成首次設定，另在已初始化的測試庫驗證唯讀成員無法重做設定。執行此組會依序建立兩對測試站 |
| `storage` | 每站只還原自己剛匯出的 ZIP 和 APB，檢查還原前副本與稽核紀錄。Restic 工作留在測試庫佇列，S3 由記憶體模擬 |
| `recognition` | 測試裝置的同意版本、個別授權與通知解析。收據使用內嵌測試圖，核對傳給本機辨識服務的位元組 |

## OpenAPI 回應驗證

Go CI 在兩個 Linux 架構上執行下方完整測試。比對器從專案根目錄讀取 `asset_openapi.yaml`。每次請求在比對動態欄位、遮蔽憑證及解析下載檔之前，先分別驗證兩站的原始回應。兩邊同樣回錯也會失敗。無效 JSON、空白 JSON、重複鍵與不符合型別的 `null` 都會被拒絕。

每個有本文的 2xx、4xx、5xx 回應都要為每種媒體類型宣告 schema。`TestResponseSchemas` 會逐一檢查。204 與 OAuth 撤銷成功的 200 應無本文，兩站的撤銷劇本都要求零位元組。OAuth 授權回傳 HTML，股票交易與股利清單依查詢參數回傳陣列或分頁物件。邀請回應與復原碼狀態只允許指定欄位。

一般錯誤要求字串 `error`。公開 API 的錯誤通常另有 `code`，全站限流可能先回傳只有 `error` 的 429。App 通知辨識的路由錯誤只回傳 `code`。驗證器會區分通知辨識的 `limited` 與全站限流，並檢查復原碼重新驗證、發票服務與交易備註衝突的回應。

在 `server/` 執行 `go test -count=1 ./cmd/parity ./internal/parity` 可單獨重跑。`TestResponseVariants` 涵蓋合法分支、遺漏欄位、型別錯誤和多餘憑證等反例。結構檢查只涵蓋規格列出的狀態和欄位，實際請求另由雙站比對及劇本的 `expect` 檢查。加上 `--go=all` 時，右站由 Go 回應。

兩站各有 1,282 個基本情境。另送 6 次 Excel 匯出、1 次股票績效 CSV 匯出、6 次 Passkey 挑戰、6 次登入或綁定準備、5 次邊界請求、5 次 STK-04 請求、15 次 TXN-01 外幣支出、16 次 TXN-02 轉帳、9 次 TXN-03 金額驗證、8 次 TXN-04 備註驗證、4 次 IMP-01 CSV 對帳匯入、6 次 OFX 對帳匯入、4 次 IMP-02／03 交易匯入、13 次 INV-01／02 發票驗證、1 次資訊看板、15 次固定收支入帳、30 次定期定額入帳、14 次股利連帶買進、57 次報表與儀表板，以及 32 次公開 API，每站共 1,531 次。固定收支入帳的案例會真的補記交易，涵蓋海外手續費、分類被刪除後標記需要處理、停用，以及改起始日後重新補記。邊界請求使用合成資料，包含一個查無代號的台股報價，以及一般登入和 API Token 各自送出 65,536 與 65,537 位元組的發票編輯請求。前者應進入欄位驗證並回傳 400，後者應在讀取本文時回傳 413。STK-04 建立一筆買進和一筆賣出，驗證單筆與混合批次都拒絕刪除必要買進，再驗證兩筆一起刪除成功。這些請求不增加基本情境的覆蓋數。

TXN-01 使用費率 1.5% 的測試信用卡。先刷 12.34 美元，匯率 32.125，分別讀回台幣 396 元的主交易和 6 元手續費，核對雙向連結。改成 0.29 美元、匯率 50、手續費 3 元後，原兩筆交易的金額應為 15 元與 3 元，日期同步變更。回到第一筆金額並指定零手續費時，必須解除連結且查不到舊手續費。同一筆交易改回自動計費，以 1.67 美元乘以 20，先按 33.40 元計費得到 1 元，若先把本金捨入成 33 元會誤算成零。最後刪除主交易，兩筆查詢均須回 404，並在兩個測試庫各自確認沒有殘留交易。

TXN-02 先保留原有的轉帳，再分別用共用帳本的 `/api/transactions/transfer` 和個人帳本的 `/api/transfers` 測試。每個入口從台幣帳戶轉到美元帳戶都應回 422 和 `CrossCurrencyTransfer`，不產生交易。同幣別另轉 81 元，以相同 `clientRef` 重送時應回傳原有的兩個 ID。讀回雙向連結後，共用帳本刪除轉出那筆，個人帳本刪除轉入那筆。兩個入口都必須查不到已刪除的兩筆交易，並核對測試庫沒有重複或殘留的資料。

TXN-03 依序送出零、負數、非數字文字。三次都須回 400，指出 `amount` 與 `ValidationError`。再以字串 `"100"` 新增，編輯時送出小數點後一個 4 和 61 個 9 的字串。Node 先轉成 JavaScript 數字，因此讀回的原幣金額為 12.5，台幣為 13。這兩個字串用來驗證現有相容行為，OpenAPI 建議的輸入型別仍為數字。

TXN-04 以含有一個 🌕 的備註新增交易。這個字元占兩個 UTF-16 單位。新增時共 200 單位，以 PATCH 加一個中文字到 201，再以 PUT 恢復到 200。每次都要讀回完整原文。這兩條編輯路由接受上述內容，不能直接套用 MCP 的備註限制。兩組最後都要刪除交易並確認查無資料，兩個測試庫也要分別檢查殘留。

為各組預留 600 次限流前的餘裕，比對測試每組最多送 590 次。退役的登入與 LINE 端點共 49 次請求，全部移到 `identity` 組，預期仍為 410。現在 `core` 組有 567 次，`investments` 組有 290 次，`api` 組有 241 次，`identity` 組有 124 次。

每組通過時會列出 `OpenAPI responses validated`，筆數須為單站請求數的兩倍。發現違規時只列站別、情境、狀態碼和規格位置，不輸出 URL、請求或回應內容。比對器以代碼 3 通知測試程式，後者仍會完成資料庫和後續組別的檢查，整體以非零代碼結束。

## PostgreSQL 雙站比對（步驟 0.7）

在上述獨立工作樹執行完整驗收，省略 `--partial` 與 `--only`。

```sh
node server/testdata/parity/local.mjs
```

每組都從同一份合成資料複製兩個 PostgreSQL 測試庫。啟動兩個 Node 站之前，先用唯讀交易確認原始內容完全一致。請求結束後，再讀一次所有使用者資料表，依主鍵比較欄位型別、資料筆數和每個值。複合主鍵依宣告順序排列。沒有主鍵的表按所有欄位排序，保留重複列。SQL NULL、空字串、精確小數和大整數分開比對。

測試站共用固定時間，各自產生真實的 UUID，由測試程式在記憶體中建立對照。一次性資料必須能對回該站的登入 Cookie、HTTP 回應、測試驗證器或本機邀請信。對照方式見 [PARITY.md](PARITY.md)。

每對測試庫都應有一行 `DB-OK`。任一組出現 `DB-DIFF` 時仍會收集後續各組差異，最後以非零狀態結束。診斷只列出表名、欄位及筆數，不列資料內容。HTTP 或環境失敗會立即中止。局部測試只用於定位問題。

## 右站換成 Go 的雙站比對（步驟 1.11）

加上 `--go=<群組>` 後，左站是參考版本的 Node，右站改成 Go 在前、參考版本在後，兩個程序共用同一個資料庫。CI 執行 `--go=all`。沒有這個參數時兩站都是參考版本，只用來檢查比對工具本身。

```sh
node server/testdata/parity/local.mjs --go=none --partial --only=core   # 全部經 Go 轉送
node server/testdata/parity/local.mjs --go=accounts,tags                # 這兩個群組由 Go 處理，其餘轉送
```

| 群組 | 意思 |
| --- | --- |
| `none` | 全部轉送，用來確認轉送本身沒有差異 |
| `all` | 登記過的操作都由 Go 處理 |
| `parity-demo` | 示範用，只有 `GET /api/health` 由 Go 處理，要單獨使用 |

每組會列出「Go 處理 12 個請求、轉送 539 個」，最後列出各操作的請求數。指定的群組只要有一個沒有請求落在 Go，結果就是失敗。

Go 站用 `go build -tags parity` 建置。測試能力只存在於這個標籤，`TestReleaseBinaryHasNoTestStation` 會建置兩種執行檔，確認正式版沒有包含。

| 項目 | Go 站的做法 |
| --- | --- |
| 時鐘 | `core.Deps.Now` 固定在 `PARITY_NOW` 或 `PARITY_ISSUANCE_NOW` |
| 識別碼 | `ids` 套件把新的 UUID 寫到描述符 3，和 Next.js 寫進同一個檔案 |
| 對外連線 | `core.Deps.HTTP` 經 Unix socket 交給右站的 Next.js 程序，由 `offline.mjs` 既有的替身回應 |
| 其他連線 | 本機位址放行。自己查網域或開連線會失敗，並記為 `unexpected` |

送出劇本前，`GET /api/parity-probe` 會先檢查前三項都接通。NTP 用的是 UDP，不經過 `core.Deps.HTTP`，目前沒有對應的替身。

Go 產生識別碼的數量和先後不必與 Node 相同。`issued.mjs` 依「哪個請求產生」和資料列內容配對，沒有寫進資料庫的識別碼不影響結果。識別碼一定要用 `ids` 套件產生，否則會被當成一般文字而出現差異。

有差異時會列出操作、處理者、欄位和兩站的型別，不列出值：

```text
[createTags/success] POST /api/tags（Go 的 tags 群組處理） 欄位 /count：Node=數字（整數） Go=字串（1 字）
DB-DIFF core public.ledger_audit_log：Go 少 1 列，出自 createTags/success
Go 站紀錄 請求處理失敗 POST /api/tags ERROR: null value in column "user_id" ...（SQLSTATE 23502）
```

## 測試資料與併發測試工具

`cmd/testkit` 為瀏覽器測試（`tests/e2e/support/testUser.ts`）建立帳號與資料，結果以 JSON 輸出。資料庫由 `TEST_DATABASE_URL` 或 `-database-url` 指定，名稱必須以 `_test` 或 `_e2e` 結尾，而且不能帶查詢參數。`JWT_SECRET` 要和測試中的伺服器相同。

```sh
go run ./cmd/testkit create-user -display-name 測試者          # {"id","email","displayName","token"}
go run ./cmd/testkit seed-category -user ID -name 旅行 -type expense
go run ./cmd/testkit seed-stock -user ID -symbol 2330 -name 台積電 -market TW
echo '[{"type":"income","amount":100}]' | go run ./cmd/testkit seed-transactions -user ID
go run ./cmd/testkit cleanup -user ID
```

併發測試用 `testdb.LockCases`，同一段測試會跑「不上鎖的對照組」與「上鎖」兩次，處理函式不必另開參數。範例見 `internal/testdb/contend_test.go`。

| 函式 | 用途 |
| --- | --- |
| `LockCases` | 建立資料庫、開滿 20 條連線、讓指定的資料表寫入前停 20 毫秒，兩組各跑一次 |
| `Contend`、`Statuses` | 對同一個 `http.Handler` 同時送出 20 個請求，統計狀態碼 |
| `DisableLocks`、`SlowWrites` | 單獨使用上面兩種效果。只關閉 `store.LockOwner` 的諮詢鎖，不影響 `FOR UPDATE` |

## Node 效能基準（步驟 0.8）

這一節是 Node 伺服器的量測紀錄。要重新量測時，在參考版本的資料夾裡執行：先 `node tools/node-reference.mjs --build`，再切到 `.node-reference`。使用本機 Docker，每次都會開一個全新的 PostgreSQL 17 測試容器。需啟動 Next.js 的測試會建立 10 萬筆合成交易與 20 個獨立登入的帳本成員。測試站僅監聽本機，停用遙測與十項排程工作。不要提供任何真實環境設定。

```sh
node server/testdata/benchmark/local.mjs --smoke
out=$(mktemp -d)
for i in 1 2 3; do
  node server/testdata/benchmark/local.mjs --latency > "$out/run-$i.log" || exit 1
done
node server/testdata/benchmark/summary.mjs "$out/run-1.log" "$out/run-2.log" "$out/run-3.log"
```

每輪從啟動 Next.js 到健康檢查成功計時，三秒後讀取伺服器程序常駐記憶體（RSS）。三條路由各暖機一次，再分別以一人和二十人同時使用，每種情形各取 40 筆。計時至完整收到回應，檢查當月支出總額、交易總數與每頁筆數。另在匯出 CSV 開始約 25 毫秒後，讓另一位成員開啟儀表板，驗證匯出尚未完成且 CSV 有 10 萬筆。每輪各自計算中位數及第 95 百分位（依小至大取第 38 筆），最後對三輪的統計量分別取中位數。

統計工具會檢查三輪的資料與執行環境是否一致，依序驗證啟動、暖身、六組各 40 筆的請求、匯出期間的儀表板查詢和結束紀錄。它會從每組原始讀值重算統計量並核對，拒絕重複使用整輪請求。下方的離線測試也會核對 [保存紀錄](testdata/node-baseline.json) 的事件摘要，能發現不影響中位數或第 95 百分位的改動。

要確認 PostgreSQL 查詢交易時掃了多少筆，可在儲存庫根目錄重算[兩版各三輪的紀錄](testdata/node-plans.json)。第一行只讀檔，不啟動伺服器。

```sh
node server/testdata/benchmark/plan-summary.mjs
node --test server/testdata/benchmark/plans.test.mjs
```

重新量測時，分別在兩個沒有環境檔的隔離工作樹建置舊版與新版。確認來源提交及各自的 `build/BUILD_ID`，兩邊使用同一份 `server/testdata/benchmark/` 測試工具。舊提交缺少工具時，在建置完成的隔離工作樹補入本版的 `local.mjs`、`run.mjs`、`metrics.mjs`、`fixture.mjs`、`offline.mjs`、`plans.mjs` 和 `plan-probe.mjs`。以下在本版儲存庫根目錄執行，先把 `PRIOR` 和 `CURRENT` 設為兩個隔離工作樹的絕對路徑。

```sh
out=$(mktemp -d) || exit 1
for i in 1 2 3; do
  (cd "${PRIOR:?}" && node server/testdata/benchmark/local.mjs --plans) > "$out/prior-$i.log" || exit 1
  (cd "${CURRENT:?}" && node server/testdata/benchmark/local.mjs --plans) > "$out/current-$i.log" || exit 1
done
node server/testdata/benchmark/plan-summary.mjs \
  "$out/prior-1.log" "$out/prior-2.log" "$out/prior-3.log" \
  "$out/current-1.log" "$out/current-2.log" "$out/current-3.log"
```

`--plans` 只在診斷時載入觀測程式。三條路由暖機後，各讓第一位成員發出一次請求。資料庫工作執行緒保留該次請求讀取交易表的 SQL 和參數，收到回應後另開連線，在唯讀交易內對每句執行 `EXPLAIN (ANALYZE, BUFFERS, TIMING OFF, FORMAT JSON)`，每句限時 15 秒，最後回滾。紀錄只保存查詢指紋、時間與計數，不保存 SQL、參數、篩選條件或完整執行計畫。

彙整時先給舊版三份日誌，再給新版三份。工具核對資料摘要、環境、暖機、路由順序與結束紀錄，拒絕重用相同的整輪計時。版本由執行者在建置時核對，日誌本身無法辨別提交。`sameReads` 表示六輪的查詢指紋與順序相同，`sameScans` 只比較交易表的掃描方式、每次迴圈筆數、迴圈次數及過濾筆數。請分開看[查詢診斷](PARITY.md#postgresql-交易查詢診斷)和完整 HTTP 延遲。

單獨驗證 PostgreSQL 工作執行緒時，可在隔離工作樹執行下列檢查。舊版另補入同版的 `waits.mjs` 與 `worker-check.mjs`。這項測試只用唯讀查詢產生整數列，不需要 Next.js 建置。每組包含一次 8,220 列和 13 次單列的合成查詢，再執行 30 次 `SELECT 1`。連續 121 組都要重用同一工作執行緒和緩衝區，並核對最大回覆的位元組數。最後關閉工作執行緒再查一次，確認能分辨執行緒更換和緩衝區重用。

```sh
node server/testdata/benchmark/local.mjs --worker-check
```

要區分完整請求裡有多少時間在等資料庫工作執行緒，可在同樣的兩個隔離工作樹執行 `--waits`。舊版需補入上面列出的測試工具，以及同版的 `waits.mjs` 和 `wait-probe.mjs`。只複製測試工具，保留各自的 `lib/pgSyncWorker.cjs`。先核對建置來源和 `build/BUILD_ID`。每輪都要讓測試命令正常結束，若測試機記憶體吃緊或已在跑長測，請錯開執行。

```sh
out=$(mktemp -d) || exit 1
for i in 1 2 3; do
  (cd "${PRIOR:?}" && node server/testdata/benchmark/local.mjs --waits) > "$out/old-$i.log" || exit 1
  (cd "${CURRENT:?}" && node server/testdata/benchmark/local.mjs --waits) > "$out/new-$i.log" || exit 1
done
node server/testdata/benchmark/wait-summary.mjs --save "$out/worker.json" \
  "$out/old-1.log" "$out/old-2.log" "$out/old-3.log" \
  "$out/new-1.log" "$out/new-2.log" "$out/new-3.log" || exit 1
node server/testdata/benchmark/wait-summary.mjs --replay "$out/worker.json"
```

每輪由第一位成員依序對三條路由各發出 40 次請求，避免把其他成員的查詢算進來。只有診斷子程序會在請求期間攔截 `Worker.postMessage` 和 `Atomics.wait`，依同一塊共享記憶體配對，從送出訊息前計時到等待回傳。若工作執行緒已先回覆，仍計入這段時間。結束後還原原函式。

- `reads` 和 `other` 表示交易表讀取與其他操作次數，彙整時列出最少與最多次數。`readUs` 與 `otherUs` 是各自等待的微秒數，包含訊息傳送、資料庫處理、結果序列化和喚醒。
- `firstWorkers` 和 `firstBuffers` 分別計算本次請求首次觀察到的工作執行緒及共享緩衝區，沿用同一物件只算一次。計數使用弱參照，避免工具本身讓物件無法回收。`maxReplyBytes` 只讀取標頭中的長度。彙整的 `transport` 按版本和輪次列出兩種物件的總數及最大單次回覆長度。這些數值不代表實體記憶體用量。
- `workerUs` 是兩類等待時間總和，`httpUs` 量到完整收到 HTTP 回應。`residualUs` 逐筆用完整時間減去等待時間，包含結果解析、應用程式處理、計時工具額外開銷和本機傳輸。以上時間都先逐筆計算，再取各輪中位數，最後取三輪中位數。各欄中位數未必能相加。
- `--save` 依序核對 `d60ad41d` 與 `fa7d3099` 的工作執行緒檔案摘要、資料摘要、暖機、720 筆請求和結束事件。檔案摘要只能辨別這兩版工作執行緒，仍需核對完整建置。資料缺漏、重複整輪、等待超過請求時間或目標檔已存在時停止。重播會重算所有讀值的摘要和統計。這批診斷與原始單人及 20 人延遲基準分開保存。

長時間觀察每輪需連續兩小時。每分鐘換一個成員讀取三條路由，記錄伺服器 RSS 和該庫的用戶端連線數，排除觀測連線。每輪含起點共 121 筆。漏取樣或中斷時，該輪必須重測。保留起點並分別檢查六個二十分鐘區間的中位數，判斷後段是否持續上升。

```sh
out=$(mktemp -d)
for i in 1 2 3; do
  node server/testdata/benchmark/local.mjs --soak > "$out/soak-$i.log" || exit 1
done
node server/testdata/verify-soak.mjs "$out"
```

最後一行可單獨重跑。它只讀取既有的 `soak-1.log`、`soak-2.log`、`soak-3.log`，核對三輪的時間序列、交易摘要、平台、架構和 Node 版本是否符合已記錄的延遲基準。輸出包含每輪及三輪合併的六段中位數，不含原始日誌。

執行中也會依序檢查啟動時間、閒置記憶體、三次暖身與每分鐘的取樣。每分鐘開始後依序查詢儀表板、交易和報表，三者耗時總和不得超過該分鐘開始到取樣完成所經過的時間。漏掉中間步驟、出現多餘欄位或無效數值都會回報錯誤。只有順序及數值正確、尚未收齊的紀錄才回傳 2。

| 結束碼 | 處理方式 |
| --- | --- |
| 0 | 三輪紀錄完整。檢視每輪六段趨勢後再記錄結論 |
| 1 | 紀錄異常。檢查指出的輪次，找出問題後只重測無效的部分 |
| 2 | 紀錄尚未齊全。顯示每輪已收到的取樣數，確認是否還在執行 |
| 3 | 有一輪的最後三個區間中位數連續上升。依 `review` 的輪次與指標查明原因 |

最後三個區間的檢查用來提醒檢視後段成長。仍須逐輪檢查六段資料，三輪總中位數可能掩蓋單輪的成長。

### 在 macOS 取樣測試站的程序記憶體

要讓作業系統在每次查詢後及閒置約 30 秒時各讀一次記憶體，可用 [macOS 取樣工具](testdata/benchmark/sample_darwin.py) 執行同一套兩小時長測。三輪各自建立新的測試庫。只適用於乾淨的隔離工作樹、本機 Docker Unix socket、Python 3 與已建置好的 Next.js。原始的 `--soak` 不需要 Python。

```sh
# 在儲存庫根目錄執行，三輪都使用同一份 fa7d3099 應用程式建置
out=$(mktemp -d)
revision=$(git rev-parse --verify 'fa7d3099^{commit}') || exit 1
for i in 1 2 3; do
  python3 -I -B server/testdata/benchmark/sample_darwin.py "$out" "$revision" "$i" || exit 1
done
node server/testdata/verify-soak.mjs --paired "$out"
```

- 提交碼必須對應建置來源，與測試工作樹的差異限於 `server/` 和 CI 設定。取樣工具另核對建置識別碼摘要，若有變更便停止。每輪使用獨立輸出，拒絕覆寫。不要指向正在執行的量測目錄。
- 只讀取本次啟動的 Next.js 子程序，並再次確認工作目錄與程序起始時間。記錄常駐記憶體、實體用量和累積讀頁次數。程序參數、連線設定、主機統計和原始診斷訊息都不會寫入紀錄。
- `python3 -I -B server/testdata/benchmark/test_sample_darwin.py` 可離線驗證計時、資料格式和輸出保護，無須 Docker。Linux CI 使用暫存的合成事件，macOS 另實際啟動本機 Node 子程序核對計數。這些測試無法取代三輪長測。

### 同步檢查三輪查詢與系統讀值

若另外從作業系統擷取三輪測試站的記憶體數值，可使用 `node server/testdata/verify-soak.mjs --paired "$out"`。這個指令只讀取檔案。一般 `--soak` 指令本身只會產生查詢日誌，沒有程序讀值的日誌請沿用上方的檢查方式。

- 每輪的 `soak-N.log` 僅保留測試器的 JSON 事件，每行一筆。另在 `soak-N/system.jsonl` 保存同一輪的配對資料，N 為 1、2、3。兩個檔案都逐行解析，遇到無效行就停止。
- 每組記錄 `minute`、查詢後的 `afterQueryKiB`、兩次讀值的 `gapSeconds`，以及 `after` 和 `idle`。兩次都要從同一測試程序取得 `residentKiB`、`footprintKiB` 及只能持平或增加的累積 `pageins`。配對須對應該分鐘的查詢後 RSS，兩次讀值相隔 25 至 35 秒。查詢完成時間加上實測間隔必須早於下一分鐘的預定查詢時間。若剛好碰到或超過界線，取樣與保存都會停止，避免將查詢中的讀值當成閒置資料。
- 執行中最多只能缺當下那一分鐘的閒置讀值。第 120 分鐘查詢完就結束，因此每輪完整時有 121 筆查詢和 120 組配對。`process` 分輪列出配對統計。計算六段中位數時略過第 0 分鐘，最後一段有 19 組。
- 每輪的 `pageins` 從第 0 分鐘查詢後算到第 119 分鐘閒置時。配對內的增量記為 `idlePageins`。前一分鐘閒置到本分鐘查詢後的增量記為 `betweenPairsPageins`，歸入本分鐘，包含等待和查詢時間。兩項在 `allPairs` 中相加等於全輪增量。六段加總另須補回第 0 分鐘配對內的增量。
- 新版三輪不得重複使用已保存的舊版取樣時間序列。報告將新版警示放在 `review`，舊版另列於 `previous.review`。任一版本有警示就回傳 3。執行途中回傳 2 代表尚未收齊，並列出各輪的查詢與配對進度。

#### 比對同一個測試帳號的三次查詢

[長測程式](testdata/benchmark/run.mjs) 每分鐘輪流使用 20 個測試帳號。報告的 `matched` 依帳號比對最後三段，例如第 61、81、101 分鐘為同一組。查詢後 RSS 有 20 組，兩種閒置讀值各有 19 組。第 120 分鐘沒有閒置讀值，計算交集時也只用 19 組。`previous` 只列舊版有記錄的查詢後 RSS，`current` 另列新版的閒置常駐記憶體和閒置程序實體用量。

- `rising` 計算三次讀值嚴格遞增的組數。`higher` 只比較最後一次是否高於第一次，包含中間曾下降的情況。
- `medianChange` 先在各組內用第三次減去第一次，再取這些差值的中位數，單位為 KiB。負值代表減少。
- `rssAndIdleFootprintRising` 計算查詢後 RSS 和閒置程序實體用量在同一組都連升的組數。

這些讀值涵蓋整個 Next.js 程序。帳號只用來對齊查詢順序，無法把記憶體用量歸給某位使用者。複查條件仍採用每輪最後三段的中位數。任何一輪有警示都要查明原因。

### 保存與重播更新後的三輪量測

`paired-soak.mjs` 對應 [fa7d3099 的延遲樣本](testdata/node-latency-fa7d3099.json)。量測目錄內的 `app-revision.txt` 必須記錄測試站實際建置的完整 Git 提交碼。每輪取樣器在啟動測試程序前寫入 `soak-N/started.txt`，核對 121 筆查詢、120 組配對及建置識別碼，並確認程序正常結束後才寫入 `soak-N/finished.txt`。兩個時間都以 UTC 記錄，精確到微秒。

同一個 Git 提交可能建置多次。取樣器把 `build/BUILD_ID` 的 SHA-256 寫入 `build.sha256`。原始三輪使用的啟動器將它記在 `audit.sha256`，保存時只讀取其中唯一的 `build/BUILD_ID` 項目。兩份檔案若同時存在，摘要必須一致。保存檔的 `buildSha256` 連同三輪量測一起計算摘要。原始識別碼和本機清單不寫入保存檔。

保存時會檢查三輪日期是否有效、時間是否重疊，以及每輪是否容得下啟動、三次暖機與計時查詢。前一輪結束時可立即開始下一輪。只要有一輪記錄開始時間，三輪都必須有。若三輪舊紀錄都只有結束時間，會用實測耗時回推最晚可能的開始時間，無法排除額外準備或清理時間的重疊。舊版未標時區的時間一律按 UTC 解讀。起訖時間只在本機保存前檢查，不寫入重播檔。

```sh
node server/testdata/paired-soak.mjs --save "$out" "$out/node-soak-fa7d3099.json"
node server/testdata/paired-soak.mjs --replay "$out/node-soak-fa7d3099.json"
```

保存時會建立新檔並立即讀回，不會覆寫既有檔案。重播只需要保存檔與專案內的參考紀錄，會從原始數值重新計算各輪中位數、配對統計和警示。原始查詢時間或程序數值即使只改一筆，未影響統計值，仍可透過摘要核對出差異。程式不收錄絕對路徑、系統診斷訊息或其他程序的資訊。

資料未齊時回傳 2 且不建立檔案。輸入錯誤、版本不符、結束紀錄缺失或檔名已存在時回傳 1。保存後仍有新舊任一版本的警示就回傳 3，此時須檢查 `review` 和 `previous.review`，不能視為長測通過。

### 重算已記錄的長測

從專案根目錄可離線重播 [新版三輪數值](testdata/node-soak-fa7d3099.json)。程式核對建置與延遲資料摘要，逐筆檢查 363 次查詢和 360 組程序讀值，再重算 [三輪統計](PARITY.md)。目前新舊兩版第一輪都有 RSS 警示，命令會回傳 3。回傳 1 表示檔案或資料不符。

```sh
node server/testdata/paired-soak.mjs --replay server/testdata/node-soak-fa7d3099.json
```

[node-soak.json](testdata/node-soak.json) 只保存測試產生的數值事件與環境識別，沒有原始程序輸出。讀取已提交的紀錄不需啟動 Docker 或連線資料庫。

```sh
node server/testdata/verify-soak.mjs --reference
```

此指令與讀取三份原始日誌使用相同的檢查與結束碼。先核對基準提交、資料庫、交易摘要和執行環境，再從 363 筆樣本重算每一輪及三輪合併的六段中位數、逐輪警示及原始事件摘要。即使改動沒有影響中位數，事件摘要仍會改變。測試驗證紀錄能否如實重播，遇到連升時指令仍會回傳 3。不得將重播測試通過記為記憶體驗收通過。

### 比對查詢後和閒置時的記憶體

執行 `node server/testdata/verify-soak.mjs --control` 會先核對上述三輪紀錄，再檢查 [獨立對照](testdata/node-control.json)。四輪的測試資料和執行環境必須相同，取樣時間序列不可重複。任何一輪出現警示都會回傳 3，對照結果不會取代原始紀錄。

對照沿用每分鐘三次查詢的節奏，沒有主動回收記憶體。每組查詢結束後，另從 macOS 讀取同一個 Next.js 行程的常駐記憶體（resident）和系統歸計給該行程的實體記憶體用量（footprint），約 30 秒後再讀一次。檔案只保留測試事件、間隔和行程數值。每組必須對應到相同分鐘與查詢後的 RSS，間隔限 25 至 35 秒。兩次取得 RSS 的時間略有不同，配對變化只比較同一來源的兩次讀值。

- `control` 沿用原本 121 筆查詢的分段規則。`allPairs` 包含第 0 至 119 分鐘，共 120 組。第 120 分鐘查詢後程序隨即結束。
- `windows` 從第 1 分鐘開始，每段最多 20 組，最後一段只有 19 組。`residentDrops` 逐對計算常駐記憶體下降次數，`dropsWithoutFootprintDrop` 計算其中實體用量持平或上升的次數。兩欄中位數之差無法代替逐對比較。

### 額外的記憶體診斷

在已建置的隔離測試工作樹執行。每次都使用全新的合成資料庫。

```sh
out=$(mktemp -d)
for i in 1 2 3; do
  node server/testdata/benchmark/local.mjs --memory > "$out/memory-$i.log" || exit 1
done
node server/testdata/benchmark/summary.mjs --memory "$out/memory-1.log" "$out/memory-2.log" "$out/memory-3.log"
```

診斷依序呼叫相同的三條路由 121 次，每次輪換一名使用者。執行時省略一分鐘的等待，在起點及每輪換完 20 名使用者後，分別要求 PostgreSQL 工作執行緒與 Next.js 主執行緒回收記憶體。數字單位是位元組。整個行程的常駐記憶體看 `rssBefore` 和 `rssAfter`，兩個執行緒各自看 `heapUsed`、`external` 與 `arrayBuffers`。後兩者涵蓋的記憶體可能重疊，不能相加。

這個模式可觀察哪些配置能被回收。它縮短了閒置時間且主動觸發回收，無法重現每分鐘的連線重建、系統記憶體壓力或當時的垃圾回收時機。`--soak` 和 `--latency` 不啟用診斷。兩小時驗證會拒絕診斷樣本。

最後一行只讀取日誌，要求三輪都符合已記錄的交易摘要、平台、架構與 Node 版本。漏掉啟動或暖身、讀值無效、複製同一輪或出現程序錯誤都會回報失敗。輸出的七個位置依序對應第 0、20、40、60、80、100、120 組。`mainKiB` 和 `workerKiB` 分別記錄主執行緒與 PostgreSQL 工作執行緒回收後的 `heapUsed` 中位數。`retainedKiB` 先加總同一輪的兩個讀值，再取三輪中位數。每一列最後才換算為最接近的整數 KiB。`rssAfterKiB` 則直接取整個行程回收後的常駐記憶體中位數。事件摘要用於核對[已保存的原始讀值](testdata/node-memory.json)，每次新量測會有不同的摘要。

### 分辨 V8 回收後的記憶體用量

若回收後的用量仍逐次上升，用相同的隔離建置另跑三輪。這組診斷同樣省略每分鐘的等待，取樣時主動回收記憶體。只讀數值計數器，沒有建立記憶體快照或擷取物件內容。

```sh
out=$(mktemp -d)
for i in 1 2 3; do
  node server/testdata/benchmark/local.mjs --heap > "$out/heap-$i.log" || exit 1
done
node server/testdata/benchmark/summary.mjs --heap "$out/heap-1.log" "$out/heap-2.log" "$out/heap-3.log"
```

報告分開列出 Next.js 主執行緒（`main`）和 PostgreSQL 工作執行緒（`worker`）。`medianKiB` 是每個取樣點的三輪中位數。`change20To120Bytes` 保留各輪第 120 組減第 20 組的位元組差值，可檢查三輪的方向是否一致。

| 欄位 | 觀察範圍 |
| --- | --- |
| `heapUsed`、`heapPhysical` | V8 堆積已用的空間，以及 V8 回報的實體用量 |
| `oldSpace`、`largeObjectSpace` | V8 的老生代空間、大型物件空間 |
| `codeSpace` | 一般與大型程式碼空間的用量合計 |
| `codeAndMetadata`、`bytecodeAndMetadata` | 編譯後程式碼與位元組碼各自連同相關中繼資料的大小 |
| `rssAfter` | 回收後整個行程的常駐記憶體 |

程式碼統計與各空間用量有重疊。請逐欄比較變化，不能直接相加或相減來推算物件大小。這些數字有助定位增長來源，無法單獨證明記憶體洩漏。兩小時長測、一般回收診斷與這組資料分開驗證。

[分項診斷紀錄](testdata/node-heap.json) 保存三次獨立測試的數值事件。下方的 `node-baseline.test.mjs` 會重算原始摘要、兩個執行緒各欄的中位數及每輪第 20 至 120 組的差值，並確認分項診斷不能混入兩小時長測。

### 對照 V8 最佳化編譯器

若要確認回收後的堆積變化是否受程式碼編譯影響，可以在同一份隔離建置各跑三輪。每輪使用新測試庫，執行 121 組查詢，按相同順序取樣 7 次。輪流使用預設設定與停用 Maglev、TurboFan 的設定，每輪都要核對完整的輸出。

```sh
out=$(mktemp -d)
for i in 1 2 3; do
  node server/testdata/benchmark/local.mjs --heap > "$out/default-$i.log" || exit 1
  node server/testdata/benchmark/local.mjs --heap-no-opt > "$out/control-$i.log" || exit 1
done
node server/testdata/benchmark/summary.mjs --heap "$out/default-1.log" "$out/default-2.log" "$out/default-3.log"
node server/testdata/benchmark/summary.mjs --heap-no-opt "$out/control-1.log" "$out/control-2.log" "$out/control-3.log"
```

只有 `--heap-no-opt` 的測試站會收到 `--no-maglev` 和 `--no-turbofan`。主執行緒與資料庫工作執行緒必須都能讀到這兩個旗標。兩種模式的計數欄位相同，重播時會驗證各輪的起始與結束模式，拒絕混用紀錄。

逐輪檢查 `change20To120Bytes` 內的已用堆積、程式碼與中繼資料、老生代及大型物件的變化。停用這兩個編譯器也會影響執行速度與垃圾回收時機，對照只能幫助定位原因。這些診斷不能代替兩小時長測，也不會改變伺服器預設設定。

[預設三輪](testdata/node-heap-default.json)與[停用最佳化三輪](testdata/node-heap-no-opt.json)分別保留數值事件及摘要。`node --test server/testdata/node-baseline.test.mjs` 會逐一重算兩種模式的差值、中位數及摘要，並確認這六輪測量彼此獨立，也未重用先前的堆積測試樣本。詳見[對照結果](PARITY.md#關閉最佳化編譯器後的變化)。

### 延長觀察各區的實體用量

要判斷實體用量升高後是否持續增長，在同一份隔離建置執行下列指令。每輪從第 0 組跑到第 180 組，每組查詢三條路由。每 20 組回收並取樣，連起點共 10 筆。這項診斷按查詢組數計算，省略每分鐘的等待。原先試跑 241 組時超過每個 IP 每 15 分鐘 600 次的上限，收到 HTTP 429，該輪作廢。改用 181 組共 543 次查詢，預留啟動和暖身請求。每輪都必須完整跑完。

```sh
out=$(mktemp -d)
for i in 1 2 3; do
  node server/testdata/benchmark/local.mjs --spaces > "$out/spaces-$i.log" || exit 1
done
node server/testdata/benchmark/summary.mjs --spaces "$out/spaces-1.log" "$out/spaces-2.log" "$out/spaces-3.log"
```

V8 的 `space_used_size` 表示已用空間，`physical_space_size` 表示實體用量。分開看新生代（new）、老生代（old）、大型物件（large）與程式碼（code）。這幾區只涵蓋部分堆積，不能相加當作整個行程的 RSS。每輪分開比較第 20 至 120 組及第 120 至 180 組，兩段查詢數不同。重播[延長診斷紀錄](testdata/node-spaces.json)時會驗證每個取樣點及兩段各自的差值。

### 以正常回收機制觀察兩小時

在同一份隔離建置上使用 `--observe-smoke` 先試跑一分鐘。確認兩個執行緒都能提供數值後，再以全新測試庫跑兩小時。請逐一執行，避免同時做大量建置。

```sh
out=$(mktemp -d)
node server/testdata/benchmark/local.mjs --observe-smoke > "$out/smoke.log" || exit 1
node server/testdata/benchmark/local.mjs --observe > "$out/events.log" || exit 1
node server/testdata/verify-soak.mjs --observe "$out/events.log"
```

每分鐘依序讀取儀表板、交易和支出報表，記錄連線數與常駐記憶體，再讀主執行緒及 PostgreSQL 工作執行緒的 V8 用量。約 30 秒後讀取閒置時的用量。兩個執行緒都不開啟 `--expose-gc`，不主動回收，也不另外送 HTTP 請求。觀察程式本身會耗用少量資源，因此這份紀錄與原始三輪長測分開存放。

- 連起點共 121 筆查詢與 120 組配對，最後一分鐘查詢後結束。重播時會拒絕短測、缺樣、時間不符或重複使用原始長測的紀錄。
- `rssKiB` 和 `connections` 沿用原本六段各 20 分鐘的中位數。配對統計 `windows` 也排除第 0 分鐘，最後一段只含第 101 到 119 分鐘的 19 組。每段分別列出 `after` 和 `idle` 的中位數，單位為位元組。陣列緩衝區已計入外部記憶體，兩者不要相加。
- 結束碼 2 代表觀察中，1 代表格式或量測有誤。完整紀錄會一併列出原始三輪與本次對照的警示。只要任一輪出現後段連升就回傳 3，即使對照結果平穩仍保留原始警示。

### 核對同一程序的系統讀值

若在測試時另外記下同一個 Node 程序的 macOS `proc_pid_rusage` 讀值，可以離線比對。上方的 `--observe` 只產生 Node 事件。系統取樣端需在收到每個 `observe` 或 `idle` 事件時，核對測試子程序的 PID 和啟動時間，再讀取該程序的數值。兩份檔案都只放逐行 JSON。若取樣時沒有記錄系統讀值，只執行單檔重播，不補造第二份資料。

```sh
node server/testdata/verify-soak.mjs --observe "$out/events.log" "$out/system.jsonl"
```

系統紀錄從第 0 分鐘交替記錄 `observe` 和 `idle`，直到第 120 分鐘的最後一次 `observe`，共 241 行。每行需要 `event`、`minute` 與 `os`。其中 `os.residentKiB` 是常駐記憶體，`os.footprintKiB` 是系統歸計給該程序的實體用量，兩者都用 KiB。`os.pageins` 是該程序累計載入頁面的次數，不能倒退。`idle` 還要提供從本分鐘查詢後到閒置讀值的實測間隔 `gapSeconds`，介於 25 至 35 秒。若另有整機的 `os.vm` 統計，重播時會丟棄，不納入報告或摘要。

- 工具逐行檢查階段與分鐘。兩份紀錄同樣未收齊時只回報進度。不同步、缺行、錯序、異常欄位或無效數值都會回報錯誤。重播只能核對檔案內的資料，程序身分要在量測時確認。
- `system.allPairs` 涵蓋第 0 至 119 分鐘，`system.windows` 與 V8 的六段配對使用相同範圍。`medianDelta` 先逐對算閒置減查詢後的差，再取中位數。常駐記憶體與程序實體用量用 KiB，兩個執行緒的已用堆積各用位元組。
- `residentDrops` 計算常駐記憶體下降的組數。其中 `dropsWithoutFootprintDrop` 表示程序實體用量未降，`dropsWithoutHeapDrop` 表示兩個執行緒合計的已用堆積未降，`dropsWithoutEitherDrop` 表示兩者都未降。這些組數可能重疊。`idlePageins` 只計入配對期間的增量，`system.pageins` 則涵蓋首個至最後一個讀值。
- `system.sha256` 同時涵蓋 Node 事件摘要及篩選後的系統樣本。系統讀值只用於分析，原始三輪及本次對照的記憶體、連線數警示仍保留。

### 新版建置的堆積與程序對照

`fa7d3099` 的三輪長測與 `d60ad41d` 使用相同的交易資料。務必使用 `--paired` 指向已驗證的新版三輪保存檔，讓對照紀錄連到正確的建置與量測摘要。新版三輪結束、同機負載穩定後，再從同一個隔離建置執行。避開映像建置、其他測試站和大量測試。

以下的 `$out` 是上方「保存與重播更新後的三輪量測」的輸出目錄。先重播確認三輪完整，若回傳 3，仍有警示要查。新的 `$control` 只用於這次對照。

```sh
primary="${out:?請先指定三輪量測的輸出目錄}/node-soak-fa7d3099.json"
node server/testdata/paired-soak.mjs --replay "$primary" || test "$?" = 3 || exit 1
revision=$(git rev-parse --verify 'fa7d3099^{commit}') || exit 1
control=$(mktemp -d) || exit 1
printf '對照目錄 %s\n' "$control"
python3 -I -B server/testdata/benchmark/sample_darwin.py "$control" "$revision" observe-smoke || exit 1
node server/testdata/observation.mjs --paired "$primary" --check-smoke "$control" || exit 1
python3 -I -B server/testdata/benchmark/sample_darwin.py "$control" "$revision" observe || exit 1
node server/testdata/observation.mjs --paired "$primary" --save "$control" "$control/observation.json" || test "$?" = 3 || exit 1
node server/testdata/observation.mjs --paired "$primary" --replay "$control/observation.json"
```

- `--check-smoke` 讀取一分鐘試跑的兩筆查詢、一次閒置觀察和三筆程序讀值。它核對起訖時間、完成事件、交易資料、Git 提交及三輪基準的建置識別碼摘要。成功時回傳 0，輸出 `{"mode":"--observe-smoke","queries":2,"pairs":1}`。這只代表試跑通過，原始警示仍保留。試跑失敗先檢查版本與取樣紀錄，再用新的輸出目錄重試。
- 正式兩小時對照使用新的測試庫。保存時再次核對建置摘要，只收錄 `observe.log` 和 `observe/system.jsonl` 的量測。試跑和正式對照都會依 Node 與作業系統各自量得的間隔檢查閒置時間，任一間隔碰到下一分鐘的查詢起點就拒絕。
- Node 負責查詢和閒置讀值的時間。macOS 取樣器收到每一筆就讀同一個測試子程序的計數，不再多等 30 秒。連最後一筆查詢共有 241 筆程序讀值。兩個執行緒的已用堆積和程序實體用量各自比較，勿直接相加。
- 保存前會核對建置版本、開始和成功結束時間。儲存與重播都會核對三輪基準，拒絕重複使用已保存的舊版對照時間序列。`review` 列新版三輪和本次對照的警示，`previous.review` 保留舊版三輪警示。任一有警示都回傳 3。兩份紀錄同步但未完成時回傳 2，輸入錯誤或檔名已存在時回傳 1，均不建立新檔。

### 舊版建置的雙檔對照

以下指令只適用於 `d60ad41d`。沒有版本標記的舊紀錄沿用這個建置。若事件檔同目錄有其他建置的 `app-revision.txt`，存檔會拒絕。

先確認兩小時的測試程序正常結束、兩份原始紀錄屬於同一個測試程序，再執行下列指令。請為每次量測選用新的檔名。若存檔時回傳 3，檔案已寫入並通過讀回檢查，仍須追查列出的警示。

```sh
node server/testdata/observation.mjs --save "$out/events.log" "$out/system.jsonl" "$out/observation.json"
node server/testdata/observation.mjs --replay "$out/observation.json"
```

存檔會先核對三輪基準，保留完整的 Node 事件、241 筆程序讀值、基準版本、資料庫版本、摘要與警示。整機的 `os.vm` 不會寫入。兩份紀錄同步但未收齊時回傳 2，不建立檔案。無效資料或目的檔已存在會回傳 1，不覆寫舊檔。

重播會重新核對基準與兩份樣本的摘要，逐一比較統計值及警示，拒絕缺樣、夾帶未列出的欄位或被修改的資料。重播能確認紀錄內部一致，程序身分與測試完成狀態仍要在量測時確認。原始長測的警示不會因對照結果而消失。

本次的[兩小時對照](testdata/node-observation.json)可在儲存庫根目錄離線重播。執行 `node server/testdata/observation.mjs --replay server/testdata/node-observation.json` 會保留第一輪 RSS 警示，結束碼為 3。分段數值見[長測紀錄](PARITY.md#以正常回收機制重測兩小時)。

### 映像大小

從儲存庫根目錄執行。舊版基準 `d60ad41d` 使用 Docker Desktop 的 `desktop-linux` 建置器。以下以同一台機器、建置器和 Linux arm64 平台，依序量測更新後的 `fa7d3099` 三次。請將大型建置與兩小時長測錯開。每次都從同一個 Git 提交匯出乾淨的建置內容，OCI 映像經管線直接交給 Go 工具，不加標籤、不推送，也不載入 Docker。

```bash
set -euo pipefail
revision=$(git rev-parse --verify 'fa7d3099^{commit}')
out=$(mktemp -d)
printf '量測目錄 %s\n' "$out"
(cd server && go build -o "$out/imagesize" ./cmd/imagesize)
test "$(docker context inspect desktop-linux --format '{{slice .Endpoints.docker.Host 0 8}}')" = 'unix:///'
for i in 1 2 3; do
  git archive --format=tar "$revision" |
    docker --context desktop-linux buildx build --builder desktop-linux --platform linux/arm64 \
      --provenance=false --output type=oci,dest=- - 2>"$out/build-$i.log" |
    "$out/imagesize" -arch arm64 -revision "$revision" > "$out/run-$i.json"
done
cat "$out/run-1.json" "$out/run-2.json" "$out/run-3.json" > "$out/images.jsonl"
"$out/imagesize" -arch arm64 -revision "$revision" -summary < "$out/images.jsonl"
```

最後一行可離線重跑。每份紀錄含呼叫端提供的完整提交編號、量測結束時間與各層壓縮位元組。工具不會從映像推測來源，請確認 `git archive` 與 `-revision` 使用同一個值。保留每次建置的日誌，任一條管線失敗都不採用該次輸出。未指定 `-revision` 時維持原本的單次量測格式。

`-summary` 要求三行紀錄的提交、平台及壓縮方式一致，時間依序遞增。它核對每層大小、層數與總數，依建置順序列出三次結果，再取中位數。快取可能使三個數字完全相同。時間檢查能拒絕同一行重複出現，仍須用建置日誌確認三次實際執行。

工具核對 OCI 索引和映像清單的格式版本、清單與設定檔的媒體類型、單一 Linux 架構、各檔大小和 SHA-256。每個 gzip 圖層都會串流解壓到結尾，驗證校驗碼與長度，計算解壓後的 SHA-256，再依清單順序逐層比對映像設定的 `rootfs.diff_ids`。若兩層壓縮後大小一樣，但順序與設定不符，量測仍會失敗且不輸出數字。

計算大小時只加總映像清單所列的壓縮位元組。索引、設定檔和未引用的內容不計入。工具不會將圖層解開到磁碟。可以在 `server/` 執行 `go test -race -count=1 ./cmd/imagesize`，只使用合成 OCI 測試檔。

舊版三次結果與 HTTP 原始樣本在 [node-baseline.json](testdata/node-baseline.json)，執行下列指令可重新計算和檢查。

```sh
node --test server/testdata/benchmark/metrics.test.mjs server/testdata/benchmark/heap.test.mjs server/testdata/benchmark/live.test.mjs server/testdata/benchmark/plans.test.mjs server/testdata/benchmark/waits.test.mjs server/testdata/node-baseline.test.mjs server/testdata/verify-soak.test.mjs
```

## Node 與 Go 的比較與長測

結論與表格在 [go-results.md](testdata/benchmark/go-results.md)。這組工具讓兩站同時開著，每個項目緊接著各量一次，用來回答三件事：Go 有沒有比較慢、一個人做重操作時會不會擋住別人、長時間執行後記憶體會不會一直增加。

需要 Linux、Docker、Go 和 Node。工作樹不能有環境檔。每個使用者用自己的來源 IP，沒有關掉或更改限流。容器網路不能對外連線，外部服務都由 [stub.mjs](testdata/benchmark/stub.mjs) 回應，S3 則是本機的 versitygw。

```sh
npm run build
docker build -f Dockerfile.go -t ap49-go:bench .
node server/testdata/benchmark/prepare.mjs up             # 建立資料庫、替身與帶有量測埠的 Go 執行檔
node server/testdata/benchmark/compare.mjs core           # 頁面速度、CSV 匯出、啟動與記憶體，約 15 分鐘
node server/testdata/benchmark/compare.mjs heavy          # 八種重操作，約 20 分鐘，電腦忙碌時要一小時
node server/testdata/benchmark/explain.mjs                # 37 個 API 的時間、SQL 次數、查詢計畫與 pprof
node server/testdata/benchmark/soak-go.mjs 5              # 長測先跑五分鐘，確認每個自動工作都成功
node server/testdata/benchmark/soak-go.mjs 120
node server/testdata/benchmark/prepare.mjs down           # 清掉所有 ap49- 開頭的容器與 ~/bench-ap49
```

- 結果逐行寫到 `~/bench-ap49/results/`，中斷時看得出跑到哪裡。`compare-summary.mjs <檔案>` 與 `soak-summary.mjs <檔案>` 產生表格。`down` 會一併刪掉結果，要保留的先複製出來。
- 加上 `--smoke` 只跑一輪，用來確認工具能動，不能拿來下結論。
- 要比較修改前後，先把舊的執行檔存成 `~/bench-ap49/assetpilot-old`，再用 `prepare.mjs go` 編譯新的，然後執行 `compare.mjs heavy --pair=old,go --ops=csv,import`。
- 量測用的 pprof 與執行階段數字由 `go build -overlay` 加進去，見 [instrument.go.txt](testdata/benchmark/overlay/instrument.go.txt)。正式的執行檔沒有這個埠。
- 比較、查詢計畫與長測共用同一個 PostgreSQL 容器，請依序執行。長測期間不要做大量建置。
- 長測每分鐘讀寫一次，並輪流做匯出、備份與績效計算。每分鐘記錄剛做完事與閒置約 30 秒後的數字。自動工作的到期時間會用資料庫調回來，讓它們每隔幾分鐘就真的執行。
- 兩小時長測請用不會被時限停掉的方式執行，例如 `setsid nohup`。量測程式中途停掉而站台還在時，用 `soak-go.mjs --resume=<紀錄檔>` 接續。
- `soak-go.mjs --fast=240` 做同樣的工作但不等待，每 20 輪強制回收後取樣，約 3 分鐘。長測的記憶體有上升時，用它分辨是洩漏還是還沒歸還的空間。
- `soak-summary.mjs` 的結束碼：0 是沒有持續上升，3 是需要複查，1 是紀錄不完整。
- [v71-suggestions.sql](testdata/benchmark/v71-suggestions.sql) 實測之後可以加的索引，只能在拋棄式副本執行。
