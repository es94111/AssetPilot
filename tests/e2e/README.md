# E2E / 視覺回歸 / 無障礙測試

對應 [issue #264](https://github.com/es94111/AssetPilot/issues/264)：補齊 E2E、視覺回歸與無障礙檢測的測試防護網。

## 涵蓋範圍

| 檔案 | 內容 |
| --- | --- |
| `login.test.ts` | 未登入導向 `/login`；登入頁渲染；介紹首頁的畫面切換、只下載看得到的圖、已登入直接進帳本 |
| `entry.test.ts` | 登入前的流程：各種登入失敗的說明、首次設定、救回帳號（連到真的伺服器）、App 轉接、AI 工具授權頁、天空的時段 |
| `dashboard.test.ts` | 首頁：收支總覽、換月份、各模組的連結、單一模組失敗、離線、第一次使用、編輯（開關、拖曳、鍵盤、組合、復原）與檢視者；「更多」頁直接導覽、搜尋及響應式重排 |
| `transactions.test.ts` | 交易列表、新增交易的分類建議；編輯／新增（頁面按鈕與 Alt+N 快捷鍵）儲存後維持已載入的筆數、位置與篩選；檢視者；回應遺失後重存 |
| `quick-add.test.ts` | 在任何頁面記一筆：只用鍵盤、算式、建議分類、注音選字、接續沒存的內容、復原、離線、外幣與手續費、轉帳、掃收據、檢視者、手機數字鍵盤與無障礙檢查 |
| `transactions-list.test.ts` | 篩選標籤與網址、返回停在原位、明細面板與網址、鍵盤與注音、就地改分類與標籤、轉帳只列一次、刪除連動、手機的篩選面板、離線、匯出、照片 |
| `transactions-batch.test.ts` | 多選與批次：說明與略過、選取跟著篩選與重讀更新、別處改過就不動、連動的筆數 |
| `transaction-invoices.test.ts` | 桌機與手機的發票收據、逐品項調整分類（成功保存與失敗還原）、明細重試、別處解除綁定後的重試與焦點回復、綁定與解除 |
| `budget.test.ts` | 新增預算 |
| `portfolio.test.ts` | 記一筆股票買進交易，持股總覽正確反映 |
| `reports.test.ts` | 統計報表本期合計、幣別與 CSV、分類明細、熱力圖鍵盤開啟零元交易及觸控預覽，核對排除統計交易 |
| `invoices.test.ts` | 發票頁：數量和首頁一致、最像的支出與理由、綁定後接著下一張、復原、記成新的一筆（回應遺失不會變兩筆）、不處理與找回、三百張、共用帳本、讀取失敗、隱藏金額與無障礙檢查 |
| `reconciliation.test.ts` | 對帳頁：由帳戶頁帶入帳戶、差額、補記、改好自動認出、標示、完成與重開、存好的格式、民國年、看不懂的列、回應遺失、檢視者與無障礙檢查 |
| `export.test.ts` | 交易記錄的 CSV 與 Excel 匯出、Restic 備份條件 |
| `import.test.ts` | CSV 匯入：先預覽再匯入、欄位對應、下載沒成功的列、檢視者、手機兩倍字級、成功、略過與錯誤分開顯示，展開全部錯誤，重選同一個檔案，失敗時的說明，分號分隔與千分位 |
| `review72.test.ts` | 第二批頁面的審查：匯入不少資料、回應遺失後重開表單不會重複記帳、對帳不拿錯帳戶的結果、備份與設定逾時說不確定、同名欄位、復原碼與權杖、定期寄送報表 |
| `consistency-pages.test.ts` | 網頁和 App 說一樣的話：帳戶的順序、固定收支的正負號與日期、長條的顏色與高對比、美元合計、按得到的大小、常用幣別、檢視者的空白說明，以及讀取時不跳動 |
| `accessibility.test.ts` | 以 [axe-core](https://github.com/dequelabs/axe-core) 掃描主要頁面（含淺色／深色主題），`critical`/`serious` 違規視為失敗 |
| `pages-from-api.test.ts` | 由瀏覽器取資料的頁面：載入中、成功、API 失敗後重試、登入過期、沒有權限，以及切換帳本後不留下前一個帳本的內容 |
| `admin.test.ts` | 管理後台：首頁先說有沒有事（沒讀到不能說都正常）、唯讀管理員看不到會被拒絕的按鈕、刪除使用者與私鑰的確認、沒收到回應時不說做好了、設定只送改過的欄位、金鑰輪替停在哪一步、照片維護、報表寄送、找不到頁面 |
| `reauth-admin.test.ts` | 整站還原、改備份位置、升權限與刪除使用者以前先確認身分 |
| `ledger-invites.test.ts` | 帳本邀請：不點信也看得到、晚點再說與快到期、拒絕、從連結打開的每一種狀態、登入頁（要用哪個信箱、LINE 內建瀏覽器、註冊名單）、加入之後的說明、寄出後傳給對方、誰加入了，以及鍵盤、320 寬、兩倍字級與減少動態 |
| `invite-link.test.ts` | 邀請信的連結到得了：從網頁信箱點、用 Apple 登入回來、登入失效、換帳號後回到同一份 |
| `session-switch.test.ts` | 登出與換人登入：離線記帳不會送到別人的帳號，按上一頁看不到前一位的資料 |
| `visual.test.ts` | 登入頁與首頁主視覺的截圖比對（淺色／深色主題） |

## 不依賴正式環境憑證

正式登入僅支援 Google／Passkey，無法在自動化測試中以真實第三方憑證重現。
`tests/e2e/support/testUser.ts` 改用 `server/cmd/testkit` 直接對 PostgreSQL 寫入測試使用者，
並以伺服器相同的 `JWT_SECRET` 簽發 `authToken` JWT，再由 Playwright 以
`context.addCookies()` 注入瀏覽器，等效於「已登入」狀態。

- 每個測試建立一個 `e2e_` 前綴、唯一亂碼 id 的全新使用者，測試之間互不影響，
  可並行執行；測試結束後自動清除該使用者的所有資料。
- 持股測試直接在 DB 建立股票代號，不呼叫 TWSE／Yahoo Finance 等外部報價 API。
- 不需要、也不會使用任何 `GOOGLE_CLIENT_SECRET` 等正式環境登入憑證。

## 本機執行

需要 `server/go.mod` 指定的 Go、Node 26 與 PostgreSQL 17。測試會寫入並刪除資料，
只接受名稱以 `_test` 或 `_e2e` 結尾的資料庫：

```bash
createdb -h localhost -U assetpilot assetpilot_e2e   # 只需一次
npm run test:e2e              # 全部 E2E / a11y / 視覺回歸測試
npm run test:e2e:ui           # Playwright UI 模式，方便除錯
npm run test:a11y             # 只跑無障礙測試
npm run test:visual           # 只跑視覺回歸測試
```

可用環境變數覆寫：`DATABASE_URL`（預設是本機的 `assetpilot_e2e`）、`JWT_SECRET`、
`PORT`、`E2E_BASE_URL`。

Playwright 會自動執行 `npm run build` 匯出靜態網頁，再由 `tools/e2e-server.mjs` 編譯並啟動 Go
送出這些網頁，和正式環境相同，過程中沒有 Node 伺服器。

要測試已經在執行的伺服器（例如容器映像），用 `E2E_BASE_URL` 指定位置，這時不建置也不啟動。
伺服器要使用同一個資料庫與 `JWT_SECRET`，並設定 `API_TOKEN_ENCRYPTION_KEY`：

```bash
E2E_BASE_URL=http://localhost:3000 DATABASE_URL=… JWT_SECRET=… npm run test:e2e
```

## 視覺回歸基準圖（baseline snapshots）

截圖比對需要與執行環境（OS／字型／GPU 算繪）完全一致的基準圖，在本機或
非 CI 環境產生的 PNG 套用到 GitHub Actions ubuntu runner 幾乎必定會因 1px
級的算繪差異而失敗。`tests/e2e/visual.test.ts-snapshots/` 內的基準圖皆是
透過 `.github/workflows/e2e.yml` 的 `workflow_dispatch` →
`update-visual-snapshots` job（在與正式 CI 相同的 ubuntu runner 上）產生，
再下載 artifact 人工檢視後提交，確保與 `e2e` job 的比對環境一致。

畫面有調整、基準圖需要更新時，請由維護者重複同樣流程：

1. 到 Actions 頁面手動觸發 `.github/workflows/e2e.yml` 的
   `workflow_dispatch`（會額外執行 `update-visual-snapshots` job）。
2. 下載該次執行產生的 `visual-snapshots` artifact。
3. 人工檢視每張截圖無異狀後，覆蓋到對應的
   `tests/e2e/visual.test.ts-snapshots/` 目錄並提交。

本機也可以執行 `npm run test:e2e:update-snapshots` 更新基準圖，但產出的
檔名會帶本機平台（例如 `-darwin.png`），不會覆蓋 CI 用的 `-linux.png`
基準圖，僅適合本機除錯比對，不要提交。

## CI

`.github/workflows/ci.yml` 的「E2E / a11y / visual」job 會在 `push`（main/dev）
與動到 Web 程式的每個 `pull_request` 時，以拋棄式的 PostgreSQL 容器
執行整套測試，結果併入 main 分支保護的必要檢查「CI 結果」；失敗時會上傳
Playwright HTML report 與（trace／影片等）test-results 作為 artifact 方便除錯。
