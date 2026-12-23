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

## 標準答案的版本管理

`testdata/reference.json` 記錄 23 組案例的筆數與 SHA-256 摘要。每組至少 2,000 筆，原始測資約 21 MB，重跑時由 Node 產生。新產生的檔案若有缺漏、額外檔案或內容不同，比對指令會失敗。JWT、Passkey、加密資料每次都重新簽發或加密，摘要只比較固定輸入和驗證結果。CSV 測試先以指定編碼解碼檔案，再呼叫現有解析器。

只有在確認參考行為或測試案例刻意改變後，才用 `node testdata/compare-golden.mjs --record testdata/golden` 重建摘要，並在 PR 說明差異。CI 只讀取已提交的摘要。現階段 Go 逐筆驗證原有十組，另十三組提供後續移植各模組時使用。
