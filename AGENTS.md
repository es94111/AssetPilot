# AssetPilot 開發指引

從儲存庫根目錄執行下列指令，除非另有標示。先看 `git status --short --branch` 和目標檔案的差異，保留現有修改。進入子目錄時確認有無更近的指引。文件、介面文字與提交說明用繁體中文。

**先選要驗證的行為。** 修正錯誤時先找能重現的最小案例，修完重跑同一案例。跨端變更合併下表適用的檢查。只改 Markdown 走第一列。產品內的教學文字和動畫走[共用檔案流程](#修改來源再產生檔案)。

## 從任務找到程式與測試

| 變更 | 從哪裡開始 | 至少驗證什麼 |
| --- | --- | --- |
| 文件 | 對照指令的實作、[套件腳本](package.json)或 [CI](.github/workflows/ci.yml) | 檢查相對路徑、圖片和標題錨點，試跑無副作用的範例。保留被其他文件引用的標題 |
| Web 頁面、互動 | `app/`、`components/features/`、`lib/`。優先沿用[共用元件](components/ui/README.md)和[頁面布局](components/layout/README.md) | Node 26，首次安裝用 `npm ci`。跑 `npm run typecheck`、`npm test`。互動改動再跑對應的[瀏覽器測試](tests/e2e/README.md)，核對桌面與窄螢幕 |
| Go 路由、帳本規則 | 由 [routes](server/internal/routes/) 找到領域套件的 `Register` 和處理函式，沿用[存取權限與交易流程](server/README.md#共用基礎) | 先看[測試前置條件](#帳本與測試資料)。在 `server/` 跑相關套件，例如 `go test -race -count=1 -run '^TestResendTogether$' ./internal/transactions` |
| 公開 API、App 呼叫、本機 MCP | [OpenAPI](asset_openapi.yaml)、`server/internal/apitoken/`、`mobile/lib/api/`、[本機轉接器](server/cmd/assetpilot-mcp/) | 跑[契約檢查](#api-契約檢查)。改權限須測允許與拒絕，改回應須核對舊版相容性 |
| 遠端 MCP | [工具規格](docs/mcp-tools.md)、`server/internal/mcpserver/`、`server/internal/mcpauth/` | 測唯讀與各寫入開關下的工具列表、實際呼叫和帳本範圍。本機工具清單無法驗證遠端行為 |
| Flutter | [行動版](mobile/README.md)、[共用元件](mobile/lib/ui/README.md)、`mobile/test/` | 在 `mobile/` 依 [CI 的 Flutter 矩陣](.github/workflows/ci.yml) 安裝相依套件，跑 `flutter analyze`、`flutter test`。iOS 用 `flutter pub get --enforce-lockfile`，Android 用 `flutter pub get`。另跑根目錄 Web 檢查 |

正式環境由 Go 提供 API、登入導向及靜態網頁。Next.js 只負責 Web 開發與匯出。改登入導向、舊網址或靜態資源時，用 [建置後的 Go 服務](README.md#開發) 或 Playwright 驗證。`npm run dev` 看不到完整的 Go 頁面導向。

## 修改來源，再產生檔案

前端產生器使用 Node 26 和 `npm ci` 安裝的套件。先看產物有無未提交的工作。產生後逐一檢視差異，連同必要的產物交付。若檢查失敗，從來源修正。

| 要改的內容 | 修改來源 | 產生與檢查 |
| --- | --- | --- |
| 文字、語系 | [共用字典](shared/i18n/README.md)及實際呼叫點 | 使用 CI 的 iOS Flutter 版本跑 `npm run i18n:generate`、`npm run check:i18n`。產生器會清理未使用的鍵 |
| 使用教學、首頁引導 | [課表](shared/guide/lessons.json)與[劇本](shared/guide/scenes.json)用同一課程 ID。首頁用[卡片](shared/guide/cards.json) | `npm run app:content` 會重建 `mobile/assets/guide/` 並改寫 `mobile/lib/generated/` 下的教學與條款。跑 `npm run check:i18n`，動畫另驗[網頁播放](tests/e2e/guide.test.ts)與 [App 播放](mobile/test/entry/guide_player_test.dart) |
| 顏色、帳戶圖示、設計數值 | [共用設計資料](shared/design/) | `npm run design:generate`、`npm run check:design`。留意 Web、Flutter 和 Go 報表信的變動 |
| SQL 查詢 | [查詢原檔](server/db/queries/)及 [sqlc 設定](server/sqlc.yaml) | 在 `server/` 跑 `sqlc generate`、`sqlc diff`，核對 `internal/dbq/` |

### API 契約檢查

`/api/v1/ledger/` 的別名來自 Go 的 `apitoken.BindLedger` 和 OpenAPI 原始操作。改綁定、權限、契約或版本後，以 Python 3.10+ 和 PyYAML 6 執行 `python3 -I -B tools/ledger_contract.py`。檢視 OpenAPI 生成區、[操作索引](docs/api-index.md)與[本機 MCP 清單](server/cmd/assetpilot-mcp/tools.json)的差異。

以下檢查不需要資料庫。確認生成內容一致，兩個 Go 測試均出現並通過。前者核對 API 路由，後者只核對目前 App 的 HTTP 方法和路徑。

```sh
python3 -I -B tools/ledger_contract.py --check
(cd server && go test -count=1 -v -run '^(TestDocumentMatchesRoutes|TestAppCallsAreServed)$' ./internal/routes ./cmd/acceptance)
```

涉及舊版 App 時，另用該版請求樣本核對登入方式、狀態碼和回應欄位。改帳本 API 或本機 MCP 權限時，依下節準備隔離資料庫，再驗證角色、權杖範圍、工具清單與寫入確認。加入本次改動的允許與拒絕案例。

```sh
(cd server && go test -race -count=1 -v -run '^(TestLedgerAPIGrants|TestLedgerAPIBoundaries|TestViewerCannotWrite|TestReadOnlyScopesAndQuery|TestWritesRequireExplicitConfirmation|TestLedgerToolRoundTrip)$' ./internal/routes ./cmd/assetpilot-mcp)
```

## 帳本與測試資料

- **共用帳本**　查詢、寫入與鎖定使用 `OwnerID`，稽核和通知辨識實際操作者 `ActorID`。測兩者不同的案例，確認編輯者寫入正確帳本、檢視者寫入遭拒且資料不變。參考 [TestViewerCannotWrite](server/internal/routes/isolation_viewer_test.go) 和[跨帳本參照測試](server/internal/routes/isolation_references_test.go)。
- **交易與金額**　沿用 [money](server/internal/money/) 和既有幣別精度。影響入帳時核對交易筆數與帳戶餘額。轉帳核對兩端，[重送同一 `clientRef`](server/internal/transactions/contend_test.go) 只入帳一次，失敗不得留下部分寫入。公開 API 要查[實際操作者稽核](server/internal/apiv1/shared_test.go)。
- **隔離環境**　只用合成資料和可拋棄的 PostgreSQL 測試庫，庫名以 `_test` 或 `_e2e` 結尾。先核對主機、庫名和用途，保密連線字串。App 預設連正式站，`flutter run` 不能當作隔離測試。
- **Go 資料庫測試**　使用 PostgreSQL 17 和不含查詢參數的 `TEST_DATABASE_URL`。[testdb](server/internal/testdb/testdb.go) 會由範本建立、清除獨立資料庫，測試角色須能在隔離實例建庫。全套平行測試按 [CI 設定](.github/scripts/start-test-postgres.sh) 準備至少 300 條連線。
- **Go 完整驗證與新舊比對**　依 [本機驗證](server/README.md#本機驗證) 另備 Node 24 參考版本和標準答案。刻意改變舊行為時記入 [PARITY.md](server/PARITY.md)，只調整受影響案例的期望值，保留凍結的參考輸出。
- **瀏覽器測試**　依 [E2E 說明](tests/e2e/README.md#本機執行) 準備 Chromium 和獨立的 `DATABASE_URL`。本機自動建站時留空 `E2E_BASE_URL`，若已設定，[Playwright](playwright.config.ts) 會直接使用指定站點。核對目標後可指定檔案，例如 `npm run test:e2e -- tests/e2e/guide.test.ts`。先比對畫面差異，確認預期後才更新基準圖。

## 交付前

1. 檢視 `git status --short`、`git diff` 和 `git diff --cached`，包含新檔。執行 `git diff --check` 和 `git diff --cached --check`。可用 [CI 範圍腳本](.github/scripts/ci-changes.sh) 判斷跨端影響，輸入每行一個變動路徑。
2. 回報改變的行為、實際執行的指令與結果。缺少測試庫或 SDK 時，繼續可獨立完成的檢查，明列未驗證範圍。快照、契約或單元測試各自只能證明涵蓋的行為。
3. 日誌和回報先移除憑證與財務資料。疑似安全問題依 [SECURITY.md](SECURITY.md) 私下處理。公開推送、合併、發版、部署、變更正式資料或啟用付費服務前，確認已取得該操作的授權。推送到 `main`、`dev` 或 `v*` 標籤會觸發[映像發布流程](.github/workflows/docker-publish.yml)，純文件改動也一樣。

以下由 Next.js 管理，適用於 Web 框架工作。版本更新須在任務範圍內。

<!-- BEGIN:nextjs-agent-rules -->

## This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

<!-- BEGIN:nextjs-agent-upgrade -->

## Next.js upgrade reminders

Upgrade reminders emitted by this project's installed Next.js CLI during `next dev` or `next build` are part of the `experimental.agentUpgrade` workflow. Follow these reminders' instructions while respecting user instructions declining upgrades.

<!-- END:nextjs-agent-upgrade -->
