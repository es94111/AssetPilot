# AssetPilot

<p align="center"><img src="logo.svg" alt="AssetPilot" width="96"></p>

AssetPilot 是可自架的繁體中文記帳與資產管理工具。用個人帳本追蹤收支、預算和投資，或邀請家人共用一本帳。自架時，帳本資料存在你指定的 PostgreSQL。

**自架請先用網頁版。** 可以把網站加到手機主畫面。目前 [iOS 和 Android App](mobile/README.md#連線到後端) 固定連到 `asset.shao.one`，連自架站需要調整 App 設定並重新建置。

[網頁版](https://asset.shao.one/) · [發行版本](https://github.com/es94111/AssetPilot/releases) · [授權](LICENSE) · [私下回報安全問題](SECURITY.md)

| 想做什麼 | 從這裡開始 |
| --- | --- |
| 開始記帳 | [首頁教學](#使用教學) · [信用卡繳費](#信用卡繳費) · [功能總覽](#功能總覽) |
| 在自己的主機上試用 | [Docker Compose](#docker-compose) · [首次登入](#首次部署與驗收) · [常見問題](#常見問題) |
| 維護既有站點 | [部署設定](#部署與維運) · [反向代理](#反向代理) · [備份與還原](#資料備份與還原) · [升級](#版本升級) |
| 設定登入與通知 | [環境變數](#環境變數) · [認證機制](#認證機制) · [手機通知](#手機-app-通知) · [金鑰輪換](#用途金鑰環啟用與輪換) |
| 串接程式或 AI 助理 | [API 操作索引](docs/api-index.md) · [本機 MCP](docs/ledger-api.md) · [遠端 MCP](docs/mcp-tools.md) |
| 修改程式或交給 AI 執行 | [本機開發](#開發) · [按變更選測試](AGENTS.md) · [專案治理](#專案治理) |

## 螢幕截圖

同一份示範帳本的首頁。電腦用側欄切換功能，手機底部可自選兩個常用入口。

<table>
  <tr>
    <td align="center" width="50%"><img src="components/public/shots/home-desktop-light.webp" width="100%" alt="首頁（淺色）"><br><sub>淺色</sub></td>
    <td align="center" width="50%"><img src="components/public/shots/home-desktop-dark.webp" width="100%" alt="首頁（深色）"><br><sub>深色</sub></td>
  </tr>
</table>

<details>
<summary>查看手機上的首頁、記帳、交易、投資和帳戶</summary>

<table>
  <tr>
    <td align="center" width="20%"><img src="components/public/shots/home-phone-light.webp" width="160" alt="首頁"><br><sub><b>首頁</b><br>這個月還能花多少</sub></td>
    <td align="center" width="20%"><img src="components/public/shots/add-phone-light.webp" width="160" alt="記一筆"><br><sub><b>記一筆</b><br>可以直接打算式</sub></td>
    <td align="center" width="20%"><img src="components/public/shots/transactions-phone-light.webp" width="160" alt="交易"><br><sub><b>交易</b><br>用店名、備註、金額找</sub></td>
    <td align="center" width="20%"><img src="components/public/shots/invest-phone-light.webp" width="160" alt="投資"><br><sub><b>投資</b><br>今天的漲跌與總報酬</sub></td>
    <td align="center" width="20%"><img src="components/public/shots/accounts-phone-light.webp" width="160" alt="帳戶"><br><sub><b>帳戶</b><br>總資產與信用卡欠款</sub></td>
  </tr>
  <tr>
    <td align="center" width="20%"><img src="components/public/shots/home-phone-dark.webp" width="160" alt="首頁（深色）"></td>
    <td align="center" width="20%"><img src="components/public/shots/add-phone-dark.webp" width="160" alt="記一筆（深色）"></td>
    <td align="center" width="20%"><img src="components/public/shots/transactions-phone-dark.webp" width="160" alt="交易（深色）"></td>
    <td align="center" width="20%"><img src="components/public/shots/invest-phone-dark.webp" width="160" alt="投資（深色）"></td>
    <td align="center" width="20%"><img src="components/public/shots/accounts-phone-dark.webp" width="160" alt="帳戶（深色）"></td>
  </tr>
</table>

</details>

## 部署教學

### Docker Compose

這條路徑適合在**全新環境**試用。需要 Git、Docker 和 Compose 外掛，在 macOS、Linux 或 WSL 的終端機執行。Compose 會拉取已發布的映像和 PostgreSQL 17，只在本機開放網站的 3000 埠。要驗證手上的原始碼，請走[本機開發](#開發)。

開始前確認 3000 埠和容器名稱 `assetpilot`、`assetpilot-postgres` 未被占用，終端機沒有沿用其他站點的 `DATABASE_URL`、`DIRECT_URL` 或部署設定。已有資料的站點請先讀[版本升級](#版本升級)。

```sh
git clone https://github.com/es94111/AssetPilot.git
cd AssetPilot
ALLOWED_ORIGINS=http://localhost:3000 docker compose up -d --wait
docker compose ps
docker compose exec postgres pg_isready -U assetpilot -d assetpilot
curl -fsS http://localhost:3000/api/health
```

兩個服務應顯示 `healthy`，PostgreSQL 回覆 `accepting connections`，網站回覆 `{"status":"ok"}`。最後一項只確認程序有回應。請完成下面的登入，確認網站能讀寫資料庫。

### 首次部署與驗收

1. 在自己的終端機執行 `docker compose logs assetpilot`，找到最新的 `[setup]` 一次性初始化憑證。若已設定 `SETUP_BOOTSTRAP_TOKEN`，請使用自己設定的值。**不要分享日誌或截圖。**
2. 以同一個瀏覽器開啟 [http://localhost:3000/setup](http://localhost:3000/setup)，輸入憑證、管理員 Email 和顯示名稱，再依裝置提示建立通行密鑰（Passkey）。首次設定不需要 Google 或 Apple 帳號。
3. 從 [登入頁](http://localhost:3000/login) 使用 Passkey 登入。看見自己的首頁與個人帳本後，在「設定 → 帳號」新增備用 Passkey 或保管好復原碼。

暫停試用可執行 `docker compose stop`，下次用 `docker compose start`。重新執行 `docker compose up` 前，請保留相同的來源設定。正式站請先設定[專用密碼、HTTPS 網址與持久儲存](#部署與維運)。

### 常見問題

| 現象 | 優先核對 |
| --- | --- |
| 健康檢查成功，登入卻回 503 | 確認應用程式的 `DATABASE_URL` 指向預期的資料庫，帳號有權限。若另設 `DIRECT_URL`，也要檢查該連線。`pg_isready` 只檢查 PostgreSQL 是否接受連線 |
| 啟動或測試出現 `unrecognized configuration parameter "transaction_timeout"` | 核對伺服器的 PostgreSQL 版本。專案的資料庫結構使用 PostgreSQL 17 的設定，請使用 17 版的獨立環境 |
| 找不到初始化憑證 | 已完成設定的站點請直接登入。新站檢查是否自行指定憑證，或重啟後已換發。見[初始化規則](#首次部署初始化) |
| Passkey 無法建立或登入 | 使用與設定完全一致的通訊協定、主機名稱與埠號。`localhost` 和 `127.0.0.1` 是不同來源。正式站請核對 HTTPS 和[反向代理](#反向代理) |
| 本機改完程式，Compose 畫面沒變 | 預設 [Compose](docker-compose.yml) 使用已發布的 `latest`。改用[開發模式](#開發)或[自行建置](#自行建置) |

## 開發

```text
Web 開發   瀏覽器 → Next.js :3000 → /api 等請求 → Go :3001 → PostgreSQL
正式環境   瀏覽器 → Go（靜態網頁、登入導向、API）           → PostgreSQL
           Flutter → Go API                                → PostgreSQL
```

### 先驗證網頁程式

在原始碼根目錄使用 [Node.js 26](package.json)。這組檢查不需要 `.env`、資料庫、Flutter SDK 或正式帳號。

```sh
node --version
npm ci
npm run typecheck
npm test
```

`node --version` 應為 `v26.x`。型別檢查須成功結束，單元測試應顯示 `fail 0`，後續的翻譯、教學內容和設計檢查也都要成功。`npm test` 的範圍是 Web 單元測試和共用檔案檢查。Go、Flutter 與瀏覽器測試各有自己的環境。

### 本機啟動

先完成上面的安裝，準備 [Go 指定版本](server/go.mod) 和獨立的 PostgreSQL 17。Compose 內建資料庫只供容器網路使用。若本機已有 PostgreSQL 17 並已建立可建庫的開發角色 `assetpilot`，可執行下列指令。第一行只需執行一次。

```sh
createdb -h 127.0.0.1 -U assetpilot assetpilot_dev
psql -h 127.0.0.1 -U assetpilot -d assetpilot_dev -c 'SELECT current_database(), version()'
```

確認輸出是 `assetpilot_dev` 和 PostgreSQL 17，再依序操作。

1. 在根目錄新建本機專用的 `.env`，設定 `DATABASE_URL=postgresql://assetpilot:YOUR_PASSWORD@127.0.0.1:5432/assetpilot_dev`，換成開發庫的實際連線資訊。若已有設定，先核對連線目標並保留原檔。可參考 [.env.example](.env.example) 的欄位，勿沿用範例密碼或金鑰。第一次啟動會產生缺少的應用金鑰，請讓設定檔可以寫入。
2. 在根目錄執行 `npm run dev`。空資料庫的初始化憑證會出現在**這個終端機**。開啟 [本機設定頁](http://localhost:3000/setup)，輸入憑證、Email 和顯示名稱，依提示建立 Passkey。
3. 到 [本機登入頁](http://localhost:3000/login) 登入並確認能看見首頁。Web 修改會即時更新，改 Go 後需重新啟動。

要驗證 Go 的頁面登入檢查、舊網址轉址或靜態檔案，先停止開發伺服器，再執行下列指令。確認 `web-dist/shell.html` 已產生，並在瀏覽器確認目標頁面的實際行為。

```sh
npm run build
ALLOWED_ORIGINS=http://localhost:3000 npm start
```

### 依變更選測試

| 工作 | 入口與環境 |
| --- | --- |
| Web 互動與畫面 | [Playwright](tests/e2e/README.md#本機執行) 使用 Chromium 及獨立的 `DATABASE_URL`。安裝瀏覽器用 `npx playwright install chromium`，執行 `npm run test:e2e` |
| Go 服務 | [本機驗證](server/README.md#本機驗證) 使用 `TEST_DATABASE_URL`。完整比對另需 Node 24 執行凍結的參考版本，Web 照常用 Node 26 |
| API 與 App 相容性 | [免資料庫的契約檢查](AGENTS.md#api-契約檢查) 核對生成檔、OpenAPI 路由和目前 App 呼叫。驗證舊版要另外使用該版請求樣本 |
| iOS 與 Android | [行動版開發](mobile/README.md#開發) 與 [CI 版本矩陣](.github/workflows/ci.yml)。App 預設連到正式服務，先用 `flutter test` 驗證，不要把自架站當成 App 的預設後端 |

**Go 資料庫和瀏覽器測試會寫入及清理資料。** 使用獨立的本機測試帳號和測試庫，庫名以 `_test` 或 `_e2e` 結尾。先核對主機與資料庫名稱，勿沿用正式環境的連線或憑證。若已設定 `E2E_BASE_URL`，Playwright 會直接使用該站點，請先確認是隔離環境。

## 使用指南

### 使用教學

第一次登入時，首頁的引導卡會示範記帳。按「記第一筆」會打開實際表單，儲存後會影響目前帳本。只想看示範時，電腦從側欄帳號選單選「使用教學」，手機網頁和 App 從「更多」開啟。

- 在首頁依序填入本月預算、現有金額和固定支出。完成的項目會打勾，換裝置後也能接著做。記過第一筆就可收起卡片。
- 超過 30 天沒記帳時，首頁會提示上次記帳日。可從今天繼續或匯入中間的紀錄。
- 在教學裡搜尋「發票」、「轉帳」或「定期定額」，查看 Web 與 App 的入口、操作動畫和預期結果。可暫停、重播，或開啟系統的「減少動態效果」。已學進度只保存在目前瀏覽器或裝置。

### 信用卡繳費

用信用卡付午餐 120 元，先記一筆信用卡「支出」。繳卡費時選「轉帳」，從銀行帳戶轉到信用卡帳戶。這樣銀行存款少 120 元、卡債少 120 元，午餐支出仍然只有一筆。

<details>
<summary>常用網址與匯出欄位</summary>

### URL 直連

任何頁面都可以直接打開、加入書籤，篩選條件也在網址上。用到一半登入過期時，重新登入後會回到原本的頁面。

| URL | 說明 |
| --- | --- |
| `/` | 公開首頁 |
| `/login` | 登入頁 |
| `/dashboard` | 首頁 |
| `/finance/transactions`, `/finance/calendar`, `/finance/invoices`, `/finance/reconciliation` | 交易、行事曆、發票、對帳 |
| `/finance/accounts` | 帳戶 |
| `/finance/budget`, `/finance/goals`, `/finance/recurring` | 預算、目標與貸款、固定收支 |
| `/finance/reports`, `/finance/info-board` | 報表、年度月表 |
| `/finance/categories`, `/finance/tags` | 分類、標籤 |
| `/stocks/portfolio`, `/stocks/transactions`, `/stocks/dividends`, `/stocks/realized`, `/stocks/performance`, `/stocks/settings` | 持股、交易、股利、損益、績效、定期定額 |
| `/settings`, `/settings/account`, `/settings/notifications`, `/settings/ledgers`, `/settings/export` | 設定總覽、帳號、通知、共用帳本、匯入匯出 |
| `/settings/mcp`, `/settings/api-integration` | AI 工具、API 與 Webhook |
| `/settings/admin` | 管理後台，只有管理員看得到 |
| `/api-credits` | API 使用與授權 |

### CSV 匯出欄位

匯出頁可選擇 CSV 或 Excel（.xlsx）；兩種格式欄位一致，Excel 版本的金額、股數與日期為原生數值／日期型別。

| 類型 | 欄位 |
| ---- | ---- |
| 交易記錄 | 日期、類型、金額、幣別、分類、帳戶、備註 |
| 分類 | 父分類／子分類、類型、顏色 |
| 股票交易 | 日期、代號、名稱、類型、股數、成交價、手續費、交易稅、帳戶、備註 |
| 股利紀錄 | 日期、代號、名稱、現金股利、股票股利、備註 |

</details>

## 功能總覽

| 需求 | 可以做的事 |
| --- | --- |
| 追蹤花費 | 收支、轉帳、信用卡、多幣別、預算、儲蓄目標、貸款與固定收支 |
| 和家人分工 | 共用帳本可分擁有者、編輯者與檢視者，分開管理個人帳與共同支出 |
| 核對資料 | 發票品項分類、對帳、照片附件、CSV 匯入、CSV 或 Excel 匯出 |
| 追蹤投資 | 台股與美股、持股成本、已實現損益、股利、定期定額及[共用帳本投資](docs/shared-ledger-investments.md) |
| 跨裝置使用 | Web 可安裝為 PWA，支援離線記帳。另有 [iOS 和 Android 專案](mobile/README.md)。可跟隨系統切換深淺色、隱藏金額與調整漲跌顏色 |

<details>
<summary>日常記帳、離線同步、投資與報表</summary>

### 收支與預算

- **首頁**：這個月還能花多少、比上月同期多花還是少花、總資產走勢、接下來七天要付的錢與待處理的事。區塊可以自己排順序或收起來
- **記一筆**：任何頁面都能打開。金額可以直接打算式，依時間與習慣建議分類；沒收到伺服器回應時會說「不確定」，再送一次也不會變成兩筆
- **交易**：依日期分組，可用帳戶、分類、標籤、金額與關鍵字篩選，條件都在網址上；轉帳是一列；可以批次改分類、改日期或刪除
- **預算**：總預算加上分類預算，超過時標示出來；可以沿用上個月或照平常花的設定
- **帳戶**：銀行、信用卡、證券、現金、電子錢包與多幣別；信用卡寫出這一期刷了多少、哪天結帳、還欠多少；可以不計入總資產
- **目標與貸款**：存錢目標依實際存的速度估算哪天達成；貸款列出每期本金與利息
- **分類與標籤**：父子兩層分類，可以自選顏色與順序；刪除前可以先把交易改到別的分類
- **固定收支**：房租、薪水、訂閱到期時自動入帳，支援外幣，同一期不會記兩次
- **行事曆**：每天花多少、哪天有固定收支與股利

### PWA 與離線記帳

- **可安裝**：附 Web App Manifest 與安裝提示，加到主畫面後以 standalone 模式開啟
- **離線可用**：Service Worker 快取靜態資源（manifest、圖示、字型、Next chunk），離線時開啟 `/offline` 說明頁；**絕不快取 API 回應或已登入頁面**，避免在共用裝置外洩財務畫面
- **離線記帳**：先載入交易畫面。離線新增的收支／轉帳存入依登入者分隔的本機佇列（localStorage），恢復連線後自動送出；切換帳號時清除前一位使用者未同步資料，且寫入後會回讀驗證，儲存空間不可用時明確提示而不謊稱已保存
- **同步衝突策略**：每筆離線交易帶 client 產生的 `clientRef`，伺服器以 `(user_id, client_ref)` 唯一索引去重——重送不產生重複交易（伺服器為最後寫入權威）；可重試錯誤（離線／5xx／429）以指數退避重試，不可重試錯誤（4xx 驗證失敗）標記失敗並提示使用者選擇「重試」或「捨棄」

### 股票投資

- **持股總覽**：持股市值、未實現損益、整體報酬率、三段策略抓股價（盤中即時／盤後收盤／備援）
- **股價自動更新**：交易時段自動抓 TWSE／TPEx 最新價寫回現價；跨使用者去重、管理員可調整間隔
- **股票交易**　依市場和商品類別計算手續費及交易稅，可手動調整。
- **股利紀錄**：TWSE 除權息自動同步；現金股利對應入款交易帳戶反查
- **實現損益**：依先進先出（FIFO）逐筆計算、今年／總損益彙總、賣出鏈式約束驗證
- **定期定額**：遇 TWSE 休市日自動順延、歷史收盤價回填、同一期避免重複入帳
- **下市標記**：凍結最後價格，後續查價自動跳過
- **美股支援**：支援美股小數股數

### 統計與排程

- **報表**：花在哪裡、每天或每月花多少，和前一段同樣長的期間比，並寫出主要差在哪一類；點分類或日期就能看是哪幾筆。網頁另有收支熱力圖與年度月表
- **定期寄送報表**：每天、每週或每月寄到自己的信箱，時間到了就寄。每月可選 1–28 日或最後一天。主要寄信通道無法使用時，會採用已設定的備援

</details>

<details>
<summary>共用帳本的邀請、角色與資料歸屬</summary>

### 共享帳本（家庭／情侶）

- 在「設定 → 帳本與成員」按「建立共用帳本」。新帳本先放好常用分類和「現金」帳戶，建好就能記；個人帳本的帳戶、分類與交易不會搬過去。
- 每個共享帳本有一位 `owner`，可邀請 `editor`（可編輯）或 `viewer`（唯讀）、變更角色、移除成員、撤銷邀請、改名與移交擁有權。沒有其他成員時可以刪除帳本。邀請以 Email 寄送，7 天內有效，只有用受邀信箱登入的人能加入。
- **收到邀請**：用受邀的信箱登入，首頁和鈴鐺就會出現邀請，不必先找到信。點信裡的連結會直接打開邀請。可以加入、拒絕或晚點再說。信箱要用 Google、Apple 或信裡的連結證明過是本人的，才看得到邀請的內容。
- **提醒對方**：寄出後可以把說明用 LINE 或其他 App 傳給對方，網址裡沒有權杖，轉傳給別人也不能加入。滿五天還沒回覆會寄一封提醒信。有人加入時通知擁有者一次。
- 邀請信使用已設定的 SMTP 或 Resend 通道。正式部署請將 `APP_URL` 設為可信任的 HTTPS 公開網址。未設定寄信服務或寄送失敗時邀請仍然保留，回應的 `mailed` 是 `false`，對方登入照樣看得到。
- 不在註冊名單上的人，收到超級管理員寄出的邀請就能建立帳號，其他成員寄的不行。已經有帳號的信箱不能再開一個。要放寬或關閉時設定 `INVITED_REGISTRATION`，見[環境變數](#環境變數)。
- 左側帳本選單切換帳戶、分類、交易（含附件／轉帳／還款）、預算、固定收支、CSV 匯入匯出及記帳報表的資料範圍。API 使用 `X-Ledger-Id`；直接開啟附件連結可使用 `ledgerId` query，兩者皆須通過即時成員授權。未指定時仍使用個人帳本。
- 所有記帳寫入會記錄帳本、操作者 ID／Email／角色及成功、失敗或拒絕結果；擁有者可查閱近期活動。共享帳本的自動固定收支採建立時的帳本時區，viewer 的唯讀請求不會觸發共享帳本自動記帳。
- **資料始終屬於帳本**：成員離開、被移除或刪除自己的帳號後，既有共享資料與稽核紀錄保留；該成員的新請求立即失去存取權。擁有者離開或刪除帳號前，要先移交給另一位成員，或刪除帳本。
- Web 與行動 App 可切換已加入的帳本。MCP、API Token 及報表排程可使用已有相應權限的共享帳本；登入憑證、使用者偏好與個人搬遷包仍依帳號管理。離線記帳同步至建立佇列時所選的帳本。
- 驗證：`server/internal/ledger` 的測試使用 PostgreSQL 驗證認證路由、邀請、角色、跨帳本參照及離開／移交／刪除。

</details>

<details>
<summary>發票配對、品項分類與 API 操作範例</summary>

### 發票清單與品項分類

- 伺服器管理員為 `INVOS_CONNECTION_ENCRYPTION_KEY` 設定一組 32 位元組的 Base64 加密金鑰。使用者在「更多 → 發票」輸入自己從發票存摺 App 建立的唯讀金鑰，選擇新發票的預設分攤方式，再同步當期或指定期別。 [發票存摺金鑰說明](https://github.com/mdata-group/invoice-mcp#1-拿金鑰)
- 發票可以在未綁定分頁查看。系統自動配對同日、同額且各只有一筆候選的支出，其他發票可手動選取支出。品項可個別分類及調整金額，支出報表以記帳實付為準。
- Web 與原生 App 的交易記錄會在已綁定支出上顯示發票號碼與店家，點選即可查看發票與品項，並逐一調整每個品項的支出分類（選了即儲存，也可選回沿用原交易分類）；只改分類不會動到分攤方式、禮券折抵與手動分攤金額。從 Web「更多」可直接開啟發票管理。
- 發票全額以禮券折抵時，可以在未綁定發票的明細標記全額折抵。系統會顯示實付零元及保留發票明細。

#### 使用 API 操作發票

在「設定 → API 整合」建立 AssetPilot API Token，勾選整合需要的權限，並以 `Authorization: Bearer <API Token>` 呼叫。發票端點使用本人個人帳本，省略 `ledgerId` 時會自動選取。

| 操作 | 端點 | Token 權限 |
| --- | --- | --- |
| 查詢發票及未綁定清單 | `GET /api/v1/invoices?bindingStatus=unlinked` | `invoices:read` |
| 查閱發票與所有品項 | `GET /api/v1/invoices/{id}` | `invoices:read` |
| 取得可綁定支出 | `GET /api/v1/invoices/{id}/candidates` | `invoices:read` 和 `transactions:read` |
| 查詢連線狀態與預設分攤 | `GET /api/v1/invoices/settings` | `invoices:read` |
| 設定金鑰、連線或預設分攤 | `PUT /api/v1/invoices/settings` | `invoices:settings:write` |
| 解除發票存摺連線 | `DELETE /api/v1/invoices/settings` | `invoices:settings:write` |
| 同步發票 | `POST /api/v1/invoices/sync` | `invoices:sync` |
| 綁定、解除綁定、分類、分攤與禮券 | `PATCH /api/v1/invoices/{id}` | `invoices:write` |

- 設定請求需提供 `allocationMethod`（`proportional` 或 `manual`）。新增或更換連線時，加上發票存摺的唯讀金鑰 `token`。金鑰會加密保存，回應提供連線狀態與預設分攤方式。解除連線後，已匯入的發票仍可查閱。
- 同步當期時可省略請求內容。指定期別時傳入如 `{"period":"11512"}` 的民國雙月期別。有禮券時，可以先查候選支出的 ID、日期、金額與備註，再用 `{"transactionId":"支出ID"}` 綁定不同金額的交易。傳入 `{"transactionId":null}` 可解除綁定。
- 分類與分攤另送一筆 PATCH，提供 `allocationMethod`、`voucherAmount` 和目前全部 `items` 的 ID、分類與手動金額。先讀取發票明細取得品項 ID。手動金額合計須等於記帳實付。只想調整品項分類時，改送 `{"itemCategories":[{"id":"品項ID","categoryId":"分類ID"}]}`（`categoryId` 為 `null` 代表沿用原交易分類），可只列單一品項，不會改變分攤、禮券與綁定金額。綁定、品項分類與分攤設定須分開送出，混在同一請求會被拒絕。 [端點欄位與回應](asset_openapi.yaml)

在自己的受信任終端機使用已設定的網站與權杖環境變數查詢未綁定發票。結果可能含個資，請在測試帳本以合成資料操作，勿分享輸出。

```bash
curl -fsS "$ASSETPILOT_URL/api/v1/invoices?bindingStatus=unlinked" \
  -H "Authorization: Bearer $ASSETPILOT_API_TOKEN"
```

</details>

<details>
<summary>匯入、匯出、稽核和系統管理</summary>

### 資料治理

- **CSV 匯出**：交易／分類／股票交易／股利紀錄；純伺服器端 stream + UTF-8 BOM + Formula Injection 防護
- **Excel 匯出**　匯出端點加上 `?format=xlsx`，保留金額與日期型別。支援檔案系統存取的瀏覽器可直接寫檔，其他瀏覽器使用 Blob 下載。
- **CSV 匯入**：互斥鎖（重入回 409）+ 全 DB transaction 原子化 + 進度回饋
- **整檔備份／還原**：下載加密 `.apb` 或上傳至 MEGA S4，支援還原 `.apb` 與舊版 `.sql`，還原前的加密副本保留最多 5 份／90 天
- **稽核日誌**：管理員與使用者分開檢視；過濾、CSV 匯出、清空、保留天數設定
- **交易照片附件**：最多 5 張、本機或 S3 儲存、讀取一律走登入授權 API

### 系統管理

- **使用者管理**：管理員可開關外部服務註冊、設定 Email 白名單、IP 白名單
- **登入稽核**：時間、IP、國家、方式、成功／失敗
- **API 使用與授權頁**：動態列出所有外部 API 來源、配額、合規授權字樣

</details>

## API 與 AI 助理

先以唯讀方式列出可用帳本和角色，再指定目標帳本。未指定帳本時通常使用個人帳本。選取帳本不會把權杖的權限限制在那一本。發票限本人個人帳本。

| 連線方式 | 使用的憑證 | 第一次如何確認 |
| --- | --- | --- |
| [遠端 MCP](docs/mcp-tools.md) | 在「設定 → AI 工具」授權，連到 `/api/mcp` | 用 `list_ledgers` 列出帳本。建立交易、信用卡還款和更新備註須依連線另開權限 |
| [本機 MCP 轉接器](docs/ledger-api.md) | `assetpilot-mcp` 使用 API Token，呼叫 `/api/v1/` | 核對工具清單與權限。需要寫入時再確認寫入開關和目標帳本 |
| [公開 REST API](docs/api-index.md) | 「設定 → API 整合」建立最小權限的 API Token | 先用 `GET /api/v1/me` 看權限，再用 `GET /api/v1/ledgers` 查角色與 ID |

每個公開 API 所需的權限列在 [OpenAPI](asset_openapi.yaml) 的 `x-required-scopes`，同列的權限必須全部具備。整合前請閱讀[公開 API 防護指南](docs/api-security-hardening.md)。

<details>
<summary>遠端寫入權限、Webhook 訂閱與投遞</summary>

### AI 助理整合（MCP）

以下開關只管理遠端連線。

- **MCP OAuth 2.1**：在 ChatGPT、Claude 等工具輸入 `https://<你的網域>/api/mcp`，透過瀏覽器登入 AssetPilot、確認權限並完成連線；完整支援 PKCE S256、rotating refresh token
- **AI 記帳寫入**（可選）：在個別憑證開啟允許建立後，AI 可使用 `create_transaction` 或 `create_credit_card_repayment`。開啟允許更新備註則可使用 `update_transaction_note`。工具沒有刪除權限。
- **逐憑證權限**：寫入能力預設關閉，在「設定 → AI 工具」逐一開關，也可以在這裡中斷連線
- **AI 標記與還原**：交易列表為 AI 建立的交易顯示徽章，可一鍵還原

> 正式環境啟用 MCP OAuth 前，務必將 `APP_URL` 設為對外 HTTPS origin。

### API Token 與 Webhook（第三方自動化整合）

- **API Token**：於 `POST /api/user/api-tokens` 建立，明文僅回傳一次，儲存時只留 SHA-256 雜湊；
  各 Token 可選擇 28 種權限中的必要項目，以
  `Authorization: Bearer ap_api_…` 呼叫。每個帳號最多 20 組啟用中的 Token，可設定到期時間與撤銷。
- **公開 REST 端點**：`GET /api/v1/transactions`（需 `transactions:read`）列出交易、
  `POST /api/v1/transactions`（需 `transactions:write`）新增交易並觸發 `transaction.created` Webhook。
  這組端點不使用 `authToken` Cookie，僅接受 Bearer 權杖；未帶／失效權杖回 401，缺少對應 scope 回 403。
- **Webhook 訂閱**：於 `POST /api/user/webhooks` 訂閱 `transaction.created`／`transaction.updated`／
  `transaction.deleted`。目標必須為公開 HTTPS 網址（拒絕 `http://`、loopback 與私網位址）。
- **HMAC 簽章**：每次投遞帶 `X-AssetPilot-Signature: t=<unix 秒>,v1=<hex>`，簽章內容為
  `${timestamp}.${rawBody}`（HMAC-SHA256，密鑰以 AES-256-GCM 加密後存於資料庫）；
  接收端可比對時間戳（容忍 5 分鐘）抵抗重放。
- **重試與紀錄**：失敗依指數退避重試（最多 5 次，30 秒起、上限 1 小時）；429／5xx 重試，
  其餘 4xx 視為永久失敗。待投遞佇列會在每次已驗證的請求中順帶排空；
  投遞紀錄可於 `GET /api/user/webhooks/deliveries` 查詢。
- **稽核**：Token 與 Webhook 的建立／更新／刪除皆寫入稽核日誌（僅記錄識別碼與名稱，
  絕不記錄 Token 明文或簽章密鑰）。
- **設定頁 UI**：於「設定 → API 整合」（`/settings/api-integration`）以介面完成上述操作，
  不需 `curl`。可勾選權限範圍建立 Token、建立／編輯／刪除 Webhook 訂閱、查詢投遞紀錄；
  Token 明文與簽章密鑰都只在建立後的一次性提示中顯示（需確認已複製才能關閉），
  簽鑰提示同時附上 `X-AssetPilot-Signature` 格式與時間戳比對說明。

> keyring 未啟用時，Webhook 簽章密鑰使用 legacy `API_TOKEN_ENCRYPTION_KEY` 加密。新設定請留空讓程式自動產生，或使用 `openssl rand -hex 32` 產生隨機金鑰。已有舊金鑰的部署可依[金鑰輪換手冊](docs/key-rotation-runbooks.md)啟用 keyring 並輪換 `api-token` 用途金鑰。舊資料完成遷移前仍需保留原金鑰。

</details>

## 部署與維運

### 正式站準備

1. **網址與登入**　設定 `APP_URL` 為站點的 HTTPS 來源，例如 `https://finance.example.org`。若另設 `ALLOWED_ORIGINS`，請列出完整允許來源，移除試用時的 localhost。完成[反向代理](#反向代理)後，從正式網址建立 Passkey。
2. **資料庫**　內建 PostgreSQL 第一次啟動前，請設定專用的 `POSTGRES_PASSWORD` 和相符的 `DATABASE_URL`，主機名為 `postgres`，使用者與資料庫預設都是 `assetpilot`。密碼放入網址時須依 URI 規則編碼。已有資料庫請按[憑證輪換手冊](docs/key-rotation-runbooks.md#postgresql-連線憑證)處理。
3. **資料保存**　保留 `assetpilot-postgres`、`assetpilot-data` 和 `assetpilot-uploads` 磁碟區。`/app/data` 存放應用設定與自動產生的金鑰。`/tmp` 須可寫入且容量足夠，見[記憶體](#記憶體)。啟用前完成一次[隔離還原](docs/restic-backup.md#隔離還原)。
4. **啟動**　在 [Compose](docker-compose.yml) 旁用不納入版控的 `.env` 或部署平台設定環境變數。執行 `docker compose config --quiet` 檢查格式，再執行 `docker compose up -d --wait`。以站點網址完成[首次登入](#首次部署與驗收)。

[Docker 映像](https://hub.docker.com/r/es94111/assetpilot)支援 `linux/amd64` 和 `linux/arm64`，以 UID 1001 執行。需要重現特定版本時，請選取[已發布版本](https://github.com/es94111/AssetPilot/releases)對應的映像標籤，並記下映像識別碼。

### 使用既有 PostgreSQL

將 `DATABASE_URL` 設為容器可連線的資料庫，保留 `/app/data` 與照片掛載。只啟動應用程式，避免另外建立 Compose 內建資料庫。

```sh
docker compose up -d --no-deps --wait assetpilot
```

Synology Container Manager 可使用同一份 Compose 設定。若使用 Supabase，請依[資料庫啟用指南](docs/supabase.md)分別設定 `DATABASE_URL` 和 `DIRECT_URL`。不使用連線池代理時，`DIRECT_URL` 可留空。

### 反向代理

反向代理負責把 HTTPS 請求轉交給 Go。主機上的代理連到 `127.0.0.1:3000`，與應用程式共用 Docker 網路的代理連到 `assetpilot:3000`。請保留原始主機名稱，讓來源設定與瀏覽器相符。

<details>
<summary>Nginx、Caddy 與 Cloudflare Tunnel</summary>

**Nginx**　以專案的 [nginx.conf](nginx.conf) 為準。範例在 Docker 網路內監聽 HTTP，對外另設 TLS 憑證與 HTTPS 入口。若代理跑在主機，記得一併調整所有 `proxy_pass`。保留覆寫來源 IP、略去查詢參數的存取紀錄，以及照片 10 MB、整庫還原和個人資料包 201 MB 的限制。還原逾時為 600 秒，代理暫存目錄應能放下整個檔案。

**Caddy**　在主機上使用時，以下列格式換上自己的網域。

```caddyfile
finance.example.org {
    reverse_proxy 127.0.0.1:3000
}
```

**Cloudflare Tunnel**　只有在站點必須經 Cloudflare 轉送時才使用 `TRUST_PROXY=cloudflare`。若另用 API Shield，請先核對[結構驗證支援的規格](https://developers.cloudflare.com/api-shield/security/schema-validation/#specifications)，專案[契約](asset_openapi.yaml)使用 OpenAPI 3.2。

</details>

### 健康檢查

[映像內建檢查](Dockerfile)定期呼叫 `/api/health`。監控請分開記錄程序是否存活、資料庫是否能查詢，以及實際登入能否完成。資料庫離線時程序仍可回應，依賴資料庫的功能可能回 503。

### 資料備份與還原

| 需要保留什麼 | 怎麼做 |
| --- | --- |
| 資料庫 | 超級管理員在「設定 → 資料匯出／匯入」下載加密的 `.apb`，或上傳到 MEGA S4。密語至少 16 個字元，分開保管。照片和原應用金鑰另存。詳見[整庫備份與還原](docs/key-rotation-runbooks.md#整庫備份與還原) |
| 設定、資料庫和照片的定期快照 | 依 [Restic 手冊](docs/restic-backup.md) 設定專用私有儲存桶。先在隔離環境確認能登入、核對交易並開啟附件 |
| 更換整套應用金鑰後搬遷 | 使用加密的 `.apm` 搬遷包。先確認新環境、備份及回復方式，依[搬遷流程](docs/key-rotation-runbooks.md#一次性金鑰遷移重新部署匯出匯入)操作。發票存摺須重新連線 |

<details>
<summary>單獨保存本機設定、憑證與照片</summary>

以下命令只備份 `/app/data` 與 `/app/uploads`，不含 PostgreSQL 與外部照片桶。壓縮檔可能含金鑰，**未加密**。請在儲存庫外的私人加密目錄執行，使用新檔名並限制存取權限。

```sh
docker run --rm --volumes-from assetpilot:ro -v "$PWD":/backup alpine \
  tar czf /backup/assetpilot-backup.tar.gz -C /app data uploads
```

還原時先把檔案解到獨立的私人目錄，核對內容和目標磁碟區。先保存現有資料，停止目標服務後再還原，避免把測試資料蓋到正式站。

</details>

### 容器維運指令

映像內的 `assetpilot` 可直接執行維運命令，沒有 shell 或 Node.js。以下兩項只查詢狀態。匯入、搬遷與啟用新金鑰會改變資料，請依對應手冊操作。

```sh
docker compose exec assetpilot assetpilot rotate:key --purpose=api-token
docker compose exec assetpilot assetpilot rootkek:openbao --status
```

| 指令 | 用途 |
| ---- | ---- |
| `rotate:key` | 輪替用途金鑰，見[用途金鑰環啟用與輪換](#用途金鑰環啟用與輪換) |
| `rootkek:openbao` | 檢查或更新由 OpenBao 包裝的 Root KEK |
| `migrate:export`、`migrate:import` | 更換所有金鑰的加密搬遷包，匯入前的副本放在 `/app/data/backups` |
| `rotate-photo-master-key` | 沒有啟用金鑰環時更換 `PHOTO_MASTER_KEY` |
| `backup:seal` | 用備份公鑰把資料夾上鎖，給自己寫的備份工作使用，見 [Restic 備份](docs/restic-backup.md#替備份裡的密鑰上鎖) |
| `healthcheck` | 給 Docker 的健康檢查使用 |

### 記憶體

<details>
<summary>容量估算、相片壓縮與還原記憶體用量</summary>

閒置時約使用 20 MB。沒有設定上限也可以執行。要限制時建議給應用程式 1 GB，會用到「壓縮舊照片」處理超大圖片時給 2 GB。PostgreSQL 在另一個容器，另外計算。

| 容器上限 | 一般使用、Restic 備份 | 還原 20 萬筆交易的整庫備份 | 壓縮 1 億像素的舊照片 | 壓縮 2.68 億像素的舊照片 |
| ---- | ---- | ---- | ---- | ---- |
| 512 MB | 可以 | 可以，最高 392 MB | 可以，最高 463 MB | 容器被強制結束 |
| 1 GB | 可以 | 可以 | 可以 | 容器被強制結束 |
| 2 GB | 可以 | 可以 | 可以 | 可以，最高 1.5 GB |

壓縮舊照片是管理後台的批次功能，平常上傳照片不會用到這麼多記憶體。2.68 億像素是程式接受的最大尺寸，手機的 4,800 萬像素照片約需要 370 MB。

程式會讀取容器的上限，用到 75% 時開始積極回收記憶體，其餘留給備份工具。要自行指定時設定 `GOMEMLIMIT`。

`/tmp` 一定要能寫入。整庫備份、個人資料包和 Restic 都在這裡放暫存檔，Restic 備份約需要資料庫加上全部照片的兩倍空間。使用唯讀檔案系統時請掛載磁碟區，或用 `TMPDIR` 指定其他位置。掛載 tmpfs 會占用容器的記憶體，只適合很小的資料量。

</details>

### 自行建置

若要以 Compose 跑手上的程式碼，依 [docker-compose.yml](docker-compose.yml) 的註解，在本機設定中把 `assetpilot` 服務的 `image:` 改為 `build: .`，保留來源、資料庫和磁碟區設定，執行 `docker compose up -d --build --wait`。單獨執行 `docker build -t assetpilot .` 只建立映像。

若要直接執行 Go，請依[本機啟動](#本機啟動)準備好環境，停止開發伺服器後在根目錄執行。

```sh
npm run build
(cd server && go build -o assetpilot ./cmd/assetpilot)
WEB_DIR=web-dist ALLOWED_ORIGINS=http://localhost:3000 ./server/assetpilot
```

請保留根目錄的 `changelog.json` 和可讀寫的本機設定。使用 Restic 備份時，`PATH` 需要包含 `restic` 與符合資料庫版本的 `pg_dump`。若要匯出容器，安裝 Trivy 後可用 [build-docker.sh](build-docker.sh) 建置、檢查並產生 `asset-manager.tar`。

### 同時執行多個副本

一般自架執行一個副本就夠，啟動不到一秒。登入用的一次性驗證碼、「剛確認過身分」的紀錄與匯入進度只存在各個副本的記憶體裡，執行兩個以上的副本時，反向代理要讓同一個人固定連到同一個副本（sticky session），否則登入與敏感操作會隨機失敗。排程、寄信、推播與備份由資料庫協調，不會重複執行。還原整庫備份時請先縮減成一個副本。

## 版本升級

先記下目前版本和映像識別碼，備份資料庫、設定、原金鑰及照片，確認還原位置。依目標版本的[發行說明](https://github.com/es94111/AssetPilot/releases)核對資料庫變更，更新後以帳戶餘額、交易、照片和再次備份驗收。

**仍在使用 v6 的站點**，重建容器前先搬出本機交易照片。以下步驟說明各次大版本切換，退版前要核對實際資料庫結構與目標版本。

<details>
<summary>從 v7 切換到 v8、v6 遷移順序與歷史退版步驟</summary>

### 從 v7 升級到 v8

以下針對 v7 到 v8.0 的介面改版。後續版本另有資料庫變更，請勿直接套用舊版的退版做法。

1. 按一次「立即備份」，再執行 `docker compose pull assetpilot` 與 `docker compose up -d`。
2. **先更新伺服器，再更新手機 App。** 新的 App 連到 v7 的伺服器時，首頁會說明伺服器還沒更新，記帳與其他頁面照常能用。舊的 App 可以繼續連 v8 的伺服器。
3. 若要換回 `es94111/assetpilot:7.0.1`，先在隔離副本確認版本相容及資料完整。

### 從 v6 升級到 v7

v7 的伺服器改用 Go，資料庫結構、登入狀態、Passkey 與加密金鑰都不變，沿用同一個資料庫與資料磁碟區。API 維持相容，少數行為的改變列在[差異紀錄](server/PARITY.md)。

1. 請將映像固定在預定的 v7 版本。先確認已經是 v6.18.0 以上的版本，並啟動過一次。更舊的版本要先更新到 v6.19.0，由它把資料庫升級完。更舊版本匯出的整庫備份也不能直接還原到 v7，要先用原本的版本還原再升級。由 SQLite 搬來的舊資料庫可以直接升級。資料庫結構不符時，v7 會停止並說明原因，不會自行修改。
2. 確認 `DIRECT_URL` 可以連線。沒有使用連線池代理時請留空。v6 只在備份與還原時使用它，v7 啟動時也會用到，連不上時網站會一直回 503。
3. 確認每個帳號都有 Google 或 Passkey 登入。v7 不提供 Apple 登入，只用 Apple 的帳號要先新增 Passkey 或連結 Google。Android App 有設定 `PLAY_INTEGRITY_ENFORCE=true` 時請先改成 `false`：v6 的 App 在登入前拿不到檢查碼，這項檢查在 v7 才會第一次真正執行。觀察幾天，登入稽核沒有 `integrity_` 開頭的失敗之後再打開。
4. 下載一份加密的整庫備份，並保留到確認新版正常為止。
5. 把交易照片移到磁碟區。照片預設存在容器裡，只有自己設定過 S3 的人不用做這一步。v6 的 Compose 設定沒有掛載照片資料夾，重新建立容器時照片會**永久消失**。照片資料夾本身可以是符號連結，但裡面不能有指向外面的連結，v8.1.0 起會拒絕讀取，請改用掛載。

   先停止網站，之後才不會有人再上傳漏掉的照片。停止的容器仍然可以複製檔案，第 6 步會用新版重新啟動。`assetpilot_` 是 Compose 專案的名稱，請用 `docker volume ls` 核對。

   ```bash
   docker compose stop assetpilot
   docker volume create assetpilot_assetpilot-uploads
   docker cp assetpilot:/app/uploads - | docker run --rm -i -v assetpilot_assetpilot-uploads:/to alpine tar x -C /to --strip-components=1
   ```

   再核對兩邊的檔案數，兩個數字要相同。不同時先不要繼續。

   ```bash
   docker cp assetpilot:/app/uploads - | docker run --rm -i alpine tar t | grep -vc '/$'
   docker run --rm -v assetpilot_assetpilot-uploads:/to alpine find /to -type f | wc -l
   ```

   在 Windows 請用 WSL 或 Git Bash 執行。PowerShell 5.1 的 `|` 會把照片當成文字處理，檔案會壞掉。

6. 換成目標版本的 Compose 設定，核對映像標籤和磁碟區名稱，保留自己修改過的設定，再更新並確認狀態。Compose 可能提醒照片的磁碟區不是由它建立，可以略過。

   ```bash
   docker compose pull assetpilot
   docker compose up -d
   docker compose ps
   docker compose logs assetpilot
   ```

7. 登入後確認帳戶餘額、交易與照片，再按一次「立即備份」。

其他改變：

- 修正了股利、定期定額、先進先出與債券 ETF 證交稅等計算規則，升級後部分損益、預算與報表的數字會改變。舊紀錄不會自動改寫，可以用唯讀的 [find-old-errors.sql](server/testdata/rules/find-old-errors.sql) 列出可能算錯的紀錄。
- 用復原碼救回帳號時，會一併撤銷 API Token 與 AI 工具連線、解除 Google 連結、停用 Webhook 並關閉推播。需要時重新建立或開啟即可，用相同信箱的 Google 帳號登入會自動連回。
- 超級管理員下載或還原整個資料庫、更換雲端備份位置、提高別人的權限或刪除別人的帳號時，登入超過五分鐘要先用 Passkey 或 Google 確認身分。
- `npm run` 的維運指令改成上面的[容器維運指令](#容器維運指令)，不再需要另外建置 `maintenance` 映像。
- `NODE_OPTIONS`、`NEXT_TELEMETRY_DISABLED` 與 `POSTGRES_SYNC_RESULT_BUFFER_BYTES` 不再有作用，可以刪除。`NODE_EXTRA_CA_CERTS` 仍然有效。
- MCP 授權頁需要 https 的 `APP_URL`，和 v6 相同。
- 使用 nginx 時請更新設定，見[反向代理](#反向代理)。預設的上傳上限 1 MB 會擋下照片與備份還原。

### 退回 v6

v7 不修改既有的資料表，換回 v6 的映像就能繼續使用，v7 期間新增的資料都會保留，不必還原備份。

1. 在 `docker-compose.yml` 將映像改成 `es94111/assetpilot:6.19.0`，並刪除 `read_only: true`。v6 需要寫入自己的快取。照片的磁碟區（`assetpilot-uploads`）要保留，拿掉的話照片會看起來全部不見。
2. 執行 `docker compose up -d`，再登入確認。

修正問題後，可以用同樣的方式再換回 v7。

</details>

## 環境變數

[`.env.example`](.env.example) 列出應用程式可讀的設定，[`docker-compose.yml`](docker-compose.yml) 定義哪些值會傳入容器。只在主機的 `.env` 新增欄位，容器不一定會收到。請同時核對服務的 `environment`，例如預設 Compose 的 `GOOGLE_CLIENT_ID` 為空，啟用 Google 時須把用戶端設定傳給服務。不要在公開紀錄輸出完整的 Compose 設定。

<details>
<summary>常用欄位、預設值與舊版遷移</summary>

| 變數 | 類別 | 說明 | 預設值 |
| ---- | ---- | ---- | ------ |
| `PORT` | 基本 | 伺服器埠號 | `3000` |
| `DATABASE_URL` | 基本 | PostgreSQL 連線字串 | Compose 預設使用內建資料庫 |
| `DIRECT_URL` | 選配 | 需要直接連線時使用的 PostgreSQL 連線字串 | 沿用 `DATABASE_URL` |
| `JWT_EXPIRES` | 基本 | 瀏覽器登入 JWT 有效期限 | `7d` |
| `APP_JWT_EXPIRES` | 基本 | App 登入 JWT 有效期限（Token 存於裝置端加密儲存） | `90d` |
| `JWT_SECRET` | 🔑 自動／舊碼相容 | keyring 未啟用時的 JWT 簽章金鑰；啟用後新 JWT 使用 `jwt` 用途金鑰，首次啟動仍會自動產生 legacy fallback | — |
| `KEYRING_ROOT_KEK` | 安全 | env provider 使用的 32-byte Root KEK（base64）；所有副本必須一致並由 Secret Manager 提供。OpenBao provider 不需設定 | — |
| `KEYRING_ENABLE` | 安全 | 首次啟用 keyring 的明確屏障；確認所有副本均支援後才設為 `true`，DB 啟用後以資料庫狀態為準 | `false` |
| `KEYRING_ROOT_KEK_PROVIDER` | 選配／安全 | `openbao` 使用自架 OpenBao Transit 保護 Root KEK；Transit 自動輪換的是包裝金鑰版本，不是 AssetPilot 用途金鑰（見下方） | `env` |
| `OPENBAO_ADDR` | OpenBao | `KEYRING_ROOT_KEK_PROVIDER=openbao` 時的 OpenBao API 位址 | — |
| `OPENBAO_TOKEN` | OpenBao／秘密 | 只允許操作指定 Transit key 的服務 token；應由 Secret Manager 注入，應用程式不會自動續期 | — |
| `OPENBAO_TRANSIT_KEY` | OpenBao | Transit 具名金鑰；限字母、數字、`-`、`_` | `assetpilot-root-kek` |
| `PHOTO_MASTER_KEY` | 舊碼相容 | keyring 停用時照片 DEK 的 legacy 包裝金鑰；keyring 啟用後新資料使用 `photo` 用途金鑰 | — |
| `API_TOKEN_ENCRYPTION_KEY` | 舊碼相容 | keyring 停用時 Webhook secret 的 legacy 加密金鑰；keyring 啟用後新資料使用 `api-token` 用途金鑰 | — |
| `ASSETPILOT_MIGRATION_KEY` | 一次性搬遷 | 僅供 `migrate:export`／`migrate:import` 使用的 32-byte base64 搬遷包金鑰；建議使用權限受限的 `--key-file` | — |
| `RECOVERY_CODE_LEGACY_PEPPER` | 舊碼相容 | 僅驗證升級前 HMAC v1 復原碼；輪換 JWT 前填入舊金鑰，直到舊碼用完、撤銷或重新產生 | — |
| `NODE_EXTRA_CA_CERTS` | 選配 | 另外信任的 CA 憑證檔（PEM），用於自簽憑證的服務。Restic 不讀取這個變數，備份庫使用自簽憑證時，另以 `SSL_CERT_FILE` 指定包含系統憑證的完整檔案 | — |
| `GOMEMLIMIT` | 選配 | Go 開始積極回收記憶體的用量，例如 `768MiB`。容器有記憶體上限時自動設為上限的 75% | 自動 |
| `ENV_PATH` | 自動 | 自動產生金鑰的存放路徑 | Compose 使用 `/app/data/.env`，本機預設 `.env` |
| `GOOGLE_CLIENT_ID` | SSO | Google OAuth Client ID（留空停用 Google 登入） | — |
| `GOOGLE_CLIENT_SECRET` | SSO | Google OAuth Client Secret | — |
| `ALLOWED_ORIGINS` | 安全 | CORS 白名單，逗號分隔（正式環境建議設定） | — |
| `INVITED_REGISTRATION` | 安全 | 收到帳本邀請、但不在註冊名單上的人能不能建立帳號。`admin` 只算超級管理員寄出的邀請，`member` 算任何成員的，`none` 都不行 | `admin` |
| `ADMIN_IP_ALLOWLIST` | 安全 | 管理員 IP 白名單，逗號分隔 | — |
| `TRUST_PROXY` | 安全 | 怎麼判斷訪客的 IP，用於限流、管理員 IP 白名單與登入紀錄。留空取 `X-Forwarded-For` 的最後一段，適合一層反向代理。`cloudflare` 取 `CF-Connecting-IP`，適合只能經過 Cloudflare 連到的網站，例如 Cloudflare Tunnel。`true` 取第一段，只有最外層的代理會覆寫這個標頭時才能用，否則訪客可以造假 | — |
| `SETUP_BOOTSTRAP_TOKEN` / `SETUP_BOOTSTRAP_TTL_MINUTES` | 安全 | 首次部署 Passkey 初始化憑證（至少 32 字元；留空則啟動時自動產生並於日誌顯示一次）與有效分鐘數 | `1440` |
| `EXCHANGE_RATE_API_KEY` | 選配 | exchangerate-api.com Key | `free` |
| `IPINFO_TOKEN` | 選配 | ipinfo.io Token，提升 IP 查詢配額 | — |
| `MEGA_S4_*` | 選配 | MEGA S4 雲端備份的 S3 相容 bucket 設定 | — |
| `TRANSACTION_PHOTO_*` | 選配 | 交易照片本機或 S3 儲存設定 | — |
| `RECEIPT_OCR_PROVIDER` / `RECEIPT_OCR_ENDPOINT` / `RECEIPT_OCR_API_KEY` | 選配 | 收據 OCR 自動帶入的供應商設定：`http`（自訂 OCR 端點；設定 API Key 時必須使用 HTTPS）或 `ocrspace`（[OCR.space](https://ocr.space/ocrapi)，只需 API Key，可用 `RECEIPT_OCR_LANGUAGE` 指定語言，預設 `cht`）。未設定供應商時維持手動輸入 | — |
| `ASSETPILOT_BACKUP_RECIPIENT` | 建議 | 備份公鑰（`age1pq1` 開頭）。設定後，Restic 備份裡的密鑰會另外上鎖，只有離線保存的私鑰打得開。[設定步驟](docs/restic-backup.md#替備份裡的密鑰上鎖) | — |
| `NOTIFICATION_AI_SETTINGS_KEY` | 選配 | 通知辨識 API Key 的加密金鑰。以 `openssl rand -hex 32` 產生，所有伺服器副本使用相同的值，還原資料庫時也需要這把金鑰 | — |
| `FCM_SERVICE_ACCOUNT` / `FCM_APP_ID` / `FCM_API_KEY` | 選配 | Android App 的通知，見[手機 App 通知](#手機-app-通知) | — |
| `APNS_KEY` / `APNS_KEY_ID` / `APNS_TEAM_ID` / `APNS_TOPIC` | 選配 | iPhone App 的通知，見[手機 App 通知](#手機-app-通知) | — |
| `EMAIL_PROVIDER_PRIMARY` / `EMAIL_PROVIDER_FALLBACK` | 寄信 | 主要／備援寄信通道可設為 `smtp` 或 `resend` | — |
| `SMTP_*` / `RESEND_*` | 寄信 | 各寄信通道的連線設定 | — |
| `APP_URL` | 公開網址 | 正式環境的對外 HTTPS origin | — |

> 💡 **寄信通道**一律由環境變數設定。`EMAIL_PROVIDER_PRIMARY` 無有效設定或寄送失敗時，會使用 `EMAIL_PROVIDER_FALLBACK` 指定的有效通道。請補齊所選通道的設定變數。兩個通道都無有效設定時，寄信服務停用。

### 升級時的設定遷移

- 將 `APP_HOST` 或 `NEXT_PUBLIC_APP_URL` 換成 `APP_URL=https://your-domain.com`，並確認 Google 已授權網站首頁與 App 回呼。若已使用 `APP_URL`，沿用同一個公開網址。
- 將 `POSTGRES_URL` 換成 `DATABASE_URL`。將 `TURNSTILE_SITE_KEY` 和 `TURNSTILE_SECRET_KEY` 分別換成 `CLOUDFLARE_TURNSTILE_SITE_KEY` 和 `CLOUDFLARE_TURNSTILE_SECRET_KEY`。請在切換版本前完成，並保留原本有效的連線或憑證值。
- 在舊版的「管理員 → 系統設定」儲存原本生效的股價自動更新狀態、更新間隔、照片儲存位置與大小上限。新版移除 `STOCK_AUTO_UPDATE_ENABLED`、`STOCK_AUTO_UPDATE_INTERVAL_MIN`、`TRANSACTION_PHOTO_DEFAULT_STORAGE`、`TRANSACTION_PHOTO_MAX_BYTES` 和 `FAKE_NOW`。預設為開啟更新、每 10 分鐘、本機儲存與 10 MiB。照片上限可填小數 MiB，或用既有管理員設定 API 以位元組設定。
- LINE 登入、記帳、提醒和 LINE 報表已停止提供。報表排程只保留 Email 寄送，僅選 LINE 的排程會停用。需要延續寄送時，在排程設定中改用 Email 並重新啟用。歷史交易與稽核紀錄保留。

</details>

### 用途金鑰環啟用與輪換

請先讀[金鑰輪換與復原手冊](docs/key-rotation-runbooks.md)。金鑰環預設停用。啟用前先驗證資料庫和金鑰備份，確認所有副本都支援相同設定，才設定 `KEYRING_ENABLE=true`。首次啟用後以資料庫的 `keyring_control.enabled` 為準。

<details>
<summary>根金鑰、手動輪換與排程</summary>

所有副本須使用同一組根金鑰（Root KEK）來源。預設由部署平台保管 `KEYRING_ROOT_KEK`，也可在新環境使用 [OpenBao Transit](docs/key-rotation-runbooks.md#openbao-root-kek-provider選用)。請勿直接替換既有根金鑰或切換來源，否則舊資料可能無法解密。換整套金鑰請走[加密搬遷](#資料備份與還原)。

#### 使用 OpenBao Transit 自動輪換（選配）

Transit 輪換的是包裝根金鑰的版本。AssetPilot 的 `jwt`、`api-token` 和 `photo` 用途金鑰分開管理。設定及重新包裝前請依[操作手冊](docs/key-rotation-runbooks.md#openbao-root-kek-provider選用)核對權限、備份與復原方式。

#### 手動輪換用途金鑰

以下以 `api-token` 為例。先執行[只讀檢查](#容器維運指令)，確認已驗證資料庫及根金鑰備份，才準備待啟用的金鑰。所有選項見[維運命令](server/cmd/assetpilot/commands.go)。

```sh
docker compose exec assetpilot assetpilot rotate:key --prepare --purpose=api-token --confirm-backup
```

將 `ROTATION_ID` 設為上一步傳回的識別碼。確認所有副本就緒後才能啟用並批次重新加密。確認參數代表操作者已完成查核。

```sh
docker compose exec assetpilot assetpilot rotate:key --activate --rotation="${ROTATION_ID:?請先確認輪換識別碼}" --confirm-backup --confirm-all-instances-ready
```

若中途暫停且要繼續原工作，使用同一個識別碼續跑。

```sh
docker compose exec assetpilot assetpilot rotate:key --resume --rotation="${ROTATION_ID:?請先確認輪換識別碼}" --confirm-backup
```

只有決定退回前一把金鑰時才執行以下命令。它會切換使用中的金鑰，已重新加密的資料仍需保留對應的解密金鑰。

```sh
docker compose exec assetpilot assetpilot rotate:key --rollback --rotation="${ROTATION_ID:?請先確認輪換識別碼}" --confirm-backup
```

`--apply` 可合併建立 pending、啟用與批次重加密。輪換工具不會退役或銷毀舊 key；回滾後也不得刪除仍被資料或備份引用的 previous key。JWT 輪換仍需依 Token 有效期限及舊 Token 相容策略評估。

### 管理後台自動輪換

Keyring 啟用後，可在「設定 → 管理後台 → 金鑰輪替」為各用途設定 1–3650 天的週期、設定預期副本數，並暫停或恢復排程。排程預設停用；啟用任一用途前，管理員必須確認資料庫備份已設定並測試。這是管理員確認，不是系統即時驗證備份健康狀態。

每個副本會定期回報心跳，並針對 pending key 執行自我測試；所有近期副本均通過 readiness 且數量達預期值後才會切換金鑰。副本不足或安全檢查失敗時不會啟用金鑰，排程會暫停並在管理後台及伺服器日誌顯示狀態；短暫錯誤最多重試三次。舊 key 不會自動銷毀，須由管理員在確認資料、備份和匯出不再依賴它之後另行處理。外部通知尚未設定，請定期檢查管理後台與伺服器日誌。

第三方外部憑證與 PostgreSQL 登入憑證採人工輪換，不由此排程管理；操作步驟請參閱[第三方憑證輪換 Runbook](docs/key-rotation-runbooks.md)。

</details>

## 認證機制

Web 與行動 App 可使用 Passkey 或已啟用的 Google 登入。iOS 與 Web 另支援使用 Apple 登入。

### 首次部署初始化

新站從 [`/setup`](#首次部署與驗收) 建立管理員。初始化憑證預設有效 24 小時。若未指定 `SETUP_BOOTSTRAP_TOKEN`，重新啟動尚未初始化的服務會換發憑證，請用最新的一次。手動指定時至少需要 32 個字元。

完成設定後，建立管理員的流程會關閉，即使日後刪除全部使用者也不會重新開放。`GET /api/setup/status` 可查看是否仍需設定。已有帳號的站點請使用既有登入或復原方式。

<details>
<summary>Google、Apple 與 Passkey 設定</summary>

### Google SSO

1. 至 [Google Cloud Console](https://console.cloud.google.com/) 建立 OAuth 2.0 用戶端 ID（類型：網頁應用程式）
2. **已授權 JavaScript 來源**：本機 `http://localhost:3000`、正式 `https://your-domain.com`
3. **已授權重新導向 URI**：本機 `http://localhost:3000/`、正式 `https://your-domain.com/`（含尾端 `/`）；使用行動 App 的 OAuth 回呼時另需加入 `https://your-domain.com/app/google-callback`
4. 設定 `GOOGLE_CLIENT_ID` 與 `GOOGLE_CLIENT_SECRET` 後啟動
5. 未設定時 Google 登入按鈕自動隱藏，不影響其他登入方式

> ⚠️ 若登入後停在 `/?code=...`，請確認重新導向 URI 與網域完全一致（含 `https://` 與尾端 `/`）。

### 使用 Apple 登入（iOS 與 Web）

1. 在 Apple Developer 為 iOS Bundle ID 開啟 Sign in with Apple。啟用 Web 時，另外登記 Services ID，並將它和網站網域關聯至同一個主要 App ID。Apple 的 Return URL 填入該網域的 `https://<網域>/api/auth/apple/callback`。 [Apple Web 設定](https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web/)
2. 由憑證管理者保管 Apple 登入專用的 `.p8` 私鑰。在伺服器設好 `APPLE_TEAM_ID`、`APPLE_KEY_ID` 及 `APPLE_PRIVATE_KEY`。另設 `APPLE_GRANT_ENCRYPTION_KEY` 為 32 bytes 的十六進位密鑰，保護資料庫中的 Apple 授權權杖，並保留原密鑰供備份還原。iOS 設定 `APPLE_CLIENT_ID` 為 App 的 Bundle ID，Web 設定 `APPLE_WEB_CLIENT_ID` 為 Services ID，及 `APPLE_WEB_REDIRECT_URI` 為 Apple 後台登記的 Return URL。參考 [環境變數範例](.env.example)。
3. 先在測試站使用同一個 Apple 帳號驗證 iOS 和 Web 的首次註冊、第二次登入、隱藏電子郵件、既有帳號綁定及刪除。若啟用了允許清單，需以 Apple 提供的登入信箱核對註冊資格，這個信箱可以是 Apple 的轉寄地址。

若部署多個伺服器副本，負載平衡器需讓發起 Apple 授權的請求與同一次回呼到達同一個副本，以讀取該副本持有的短效授權狀態。

既有使用者可先用原本的方式登入，再到「設定 → 帳號」綁定 Apple。解除綁定、復原帳號或刪除帳號時，伺服器會將加密的 Apple 權杖排入撤銷。遇到暫時性錯誤時會重試，待撤銷權杖最多保留 30 天。若舊帳號缺少撤銷所需的權杖，使用者仍可刪除帳號，並可從 Apple 帳號設定停止使用「使用 Apple 登入」。若服務會寄信到 Apple 轉寄地址，請另外登記寄件來源。 [Apple 刪除帳號與撤銷](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple) · [Apple 電子郵件轉寄](https://developer.apple.com/help/account/capabilities/configure-private-email-relay-service/)

### Passkey（WebAuthn）

登入後到「設定 → 帳號」的登入方式新增。支援 Touch ID / Face ID / Windows Hello / 硬體金鑰。

</details>

### 手機 App 通知

信用卡結帳、預算超標與股利發放時，通知打開過「設定 → 手機通知」的手機。Android 經過 Google 的 FCM，iPhone 由伺服器直接送到 Apple 的 APNs。通知只說明是哪一類的事，不含金額、帳戶、分類或股票名稱。兩個平台可以只設定一個。

<details>
<summary>Android FCM 與 iPhone APNs 設定</summary>

設定寫在 `docker-compose.yml` 旁邊的 `.env`，每個值一行，改完執行 `docker compose up -d` 重新啟動。從舊版更新的人要先換成新版的 `docker-compose.yml`，或把裡面 `FCM_`、`APNS_` 開頭的幾行加進自己的檔案。有多個執行個體時，每一個都要設定相同的值。

金鑰持有人請在私人終端機將多行金鑰檔轉成一行 Base64。輸出仍是機密，勿存入 Git、日誌或聊天紀錄。

```bash
base64 < 金鑰檔 | tr -d '\n'
```

Windows 可用 PowerShell。

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path '金鑰檔')))
```

**Android**

1. 在 [Firebase 主控台](https://console.firebase.google.com/)建立專案（Analytics 可以關掉），加入 Android App，套件名稱填 `com.assetpilot.assetpilot`。
2. 下載 `google-services.json`，把 `mobilesdk_app_id` 填進 `FCM_APP_ID`，`current_key` 填進 `FCM_API_KEY`。檔案不用放進專案。
3. 在 [Google Cloud 主控台](https://console.cloud.google.com/iam-admin/serviceaccounts)選同一個專案，建立服務帳戶，角色選「Firebase Cloud Messaging API 管理員」，再建立 JSON 金鑰。
4. 用上面的指令把 JSON 金鑰檔轉成 Base64，填進 `FCM_SERVICE_ACCOUNT`。

App 從所連線的伺服器取得 FCM 設定。若要使用自架站的 Firebase 專案，先確認自己的 App 版本已連到該站，詳見[後端連線設定](mobile/README.md#連線到後端)。

**iPhone**

1. 在 [Apple Developer](https://developer.apple.com/account/resources/identifiers/list) 打開主 App 的 Identifier，勾選 Push Notifications。要先完成這一步，含通知功能的 App 才能簽署。
2. 在 Keys 建立一把勾選 APNs 的金鑰，環境要包含 Production。只選 Sandbox 的金鑰不能通知從 App Store 或 TestFlight 安裝的 App，建立後也不能改。`.p8` 只能下載一次，請存進密碼管理器。
3. 用上面的指令把 `.p8` 轉成 Base64，填進 `APNS_KEY`，Key ID 與 Team ID 填進 `APNS_KEY_ID` 與 `APNS_TEAM_ID`。

APNs 金鑰屬於簽署 App 的開發者帳號。自架網站可選用加到主畫面的網頁版通知。

</details>

<details>
<summary>iPhone 通知辨識與記帳草稿</summary>

### iPhone 手機通知自動記帳

1. 在伺服器設定 `NOTIFICATION_AI_SETTINGS_KEY`。以超級管理員開啟 Web **設定 → 管理後台 → 通知辨識**，填入 OpenAI 相容的公開 HTTPS Base URL 或完整 `/chat/completions` 網址、API Key 和模型名稱。畫面預填 Gemini 官方相容端點與 `gemini-3.5-flash-lite`，請使用已開啟計費的 Gemini 專案。 [Gemini 相容 API](https://ai.google.dev/gemini-api/docs/openai) · [Gemini 資料使用條款](https://ai.google.dev/gemini-api/terms)
2. 儲存後用「測試連線」驗證合成消費通知。後端預設關閉，完成 App 端驗收後再開放使用。更換網址時重新輸入 Key。更換網址或模型後，iPhone 會要求重新同意。
3. 在 iOS 27 或更新版本的 iPhone 開啟 **更多 → 設定與說明 → 設定 → 手機通知自動記帳**，確認辨識服務資料後啟用。在捷徑加入「收到通知」自動化和 AssetPilot 的「從通知建立記帳草稿」動作，設定來源及通知變數。已首次解鎖的 iPhone 可在允許鎖定時執行後由捷徑呼叫背景動作。 [Apple 通知觸發器](https://support.apple.com/en-us/guide/shortcuts/apd932ff833f/10.0/ios/27)
4. 付款後在 **記帳 → 草稿 → 通知草稿** 核對幣別、金額、日期、商家及帳戶，於個人帳本確認入帳。草稿加密留在接收通知的 iPhone。若離線或遇到供應商限流，App 在前景連線時會到期重試。下次開啟 App 或執行捷徑也會處理等待重試的通知及清除逾期文字。

來源清單顯示 App 名稱與驗證狀態。Google 錢包的感應付款與 Samsung Pay 無法在 iPhone 上直接提供付款 App 通知，可選擇會發送消費通知的發卡銀行 App。 [Google 錢包](https://support.google.com/wallet/answer/12059331?hl=en) · [Samsung Wallet](https://www.samsung.com/tw/samsung-pay/supported-devices/)

</details>

## 安全性

若看到不屬於自己的資料，請停止操作，依 [SECURITY.md](SECURITY.md) 私下回報。管理員可查閱[公開 API 防護](docs/api-security-hardening.md)、[金鑰輪換](docs/key-rotation-runbooks.md)與[隔離還原](docs/restic-backup.md#隔離還原)。

## 外部 API 來源

網站的 `/api-credits` 與[供應商清單](lib/external-apis.json)列出整合用途與服務連結。啟用選用的登入、通知、發票、辨識、寄信或備份服務前，請查看 `/privacy` 說明的資料分享範圍和供應商條款。

## 專案治理

- **回報問題**　一般錯誤與功能建議請至 [GitHub Issues](https://github.com/es94111/AssetPilot/issues)，附版本、可重現步驟、預期和實際結果。只提供合成範例。
- **修改程式**　依 [AGENTS.md](AGENTS.md) 選擇驗證方式。[CI 流程](.github/workflows/ci.yml) 依路徑判斷檢查範圍。PR 請說明行為改變、已執行的檢查及仍待確認的部分。
- **查版本差異**　參考[更新紀錄](changelog.json)、[軟體需求與歷史規格](SRS.md)、[Node 與 Go 差異](server/PARITY.md)。目前 API 以[契約](asset_openapi.yaml)及[對應測試](server/internal/routes/openapi_test.go)核對。

## 授權

本專案採用 [GNU Affero General Public License v3.0](LICENSE)。透過網路提供修改版本時，請閱讀授權第 13 條關於向使用者提供對應原始碼的規定。
