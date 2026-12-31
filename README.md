# AssetPilot — 資產管理

<p align="center">
  <img src="logo.svg" alt="AssetPilot Logo" width="120">
</p>

<p align="center">
  記錄日常收支、安排每月預算，並在同一處查看帳戶、持股與股利。<br>
  現可使用網頁版，iPhone 與 Android 商店版正在準備。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-8.6.0-blue" alt="version">
  <img src="https://img.shields.io/badge/go-1.27-00ADD8" alt="go">
  <img src="https://img.shields.io/badge/next.js-16.x-000000" alt="next.js">
  <img src="https://img.shields.io/badge/認證-Google%2FApple%2FPasskey-green" alt="auth">
  <img src="https://img.shields.io/badge/openapi-3.2.0-6BA539" alt="openapi">
  <img src="https://img.shields.io/badge/docker-ready-2496ED" alt="docker">
  <img src="https://img.shields.io/badge/license-AGPL--3.0-blue" alt="license">
</p>

---

## 目錄

- [專案優勢](#專案優勢)
- [螢幕截圖](#螢幕截圖)
- [部署教學](#部署教學)
- [環境變數](#環境變數)
- [反向代理](#反向代理)
- [認證機制](#認證機制)
- [功能總覽](#功能總覽)
- [使用指南](#使用指南)
- [資料治理](#資料治理)
- [安全性](#安全性)
- [外部 API 來源](#外部-api-來源)
- [專案治理](#專案治理)
- [授權](#授權)

---

## 專案優勢

AssetPilot 把記帳、每月預算和資產追蹤放在一起，也可透過共用帳本和家人分工記錄。

| 優勢 | 說明 |
| ---- | ---- |
| 🏠 **自架，資料自控** | 帳本存放在你指定的 PostgreSQL。需要異地備份時，可選擇將加密檔上傳至 MEGA S4。 |
| 🐳 **Docker Compose 部署** | 啟動應用程式與 PostgreSQL，並從設定頁建立管理員 Passkey。 |
| 📊 **台股深度整合** | 串接 TWSE 與櫃買中心查詢股價及同步除權息、FIFO **全精度逐筆損益**（decimal.js）、定期定額自動順延休市日、下市凍結處理。 |
| 💱 **多幣別支援** | 串接 exchangerate-api.com 查詢匯率，ISO 4217 白名單驗證，台股／美股／外幣一體管理。 |
| 🔐 **無密碼登入** | 支援 Passkey（WebAuthn）與選用的 Google 登入。 |
| 🛡️ **安全可審計** | CSP、CORS 來源控制、記憶體內速率限制、路徑遊走偵測、Formula Injection 防護；匯出匯入、備份還原、登入嘗試全部留下稽核軌跡。 |
| 🤖 **AI 助理整合** | 支援 **MCP OAuth 2.1**，可將 ChatGPT、Claude 等 AI 工具直接連到你的帳本，讓 AI 幫你記帳；PAT 相容模式與逐憑證寫入權限控制。 |
| 🧭 **URL-first SPA** | 任何頁面可直連、可書籤、可分享；F5 重整不掉頁；上一頁／下一頁完整還原。 |
| 📦 **純伺服端 CSV** | 匯出含 UTF-8 BOM + Formula Injection 防護；匯入採 DB transaction 原子化，失敗整批回滾。 |
| 🌗 **自己的看法** | 跟隨系統、淺色或深色；股票紅漲綠跌或綠漲紅跌；在外面可以一鍵隱藏金額。每台裝置各自記住。 |
| 📱 **電腦、手機、App 同一套介面** | 電腦是側欄，手機是底部五格，其中兩格可以自己選。網頁可以安裝成 PWA，離線記的帳在恢復連線後自動送出；另有 Android 與 iPhone App。 |

---

## 螢幕截圖

> 都是示範帳本的實際畫面。電腦、手機與 App 是同一套介面，首頁的天空會跟著時間變化。

<table>
  <tr>
    <td align="center" width="50%"><img src="components/public/shots/home-desktop-light.webp" width="100%" alt="首頁（淺色）"><br><sub>淺色</sub></td>
    <td align="center" width="50%"><img src="components/public/shots/home-desktop-dark.webp" width="100%" alt="首頁（深色）"><br><sub>深色</sub></td>
  </tr>
</table>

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

---

## 部署教學

AssetPilot 需要 PostgreSQL。建議使用 Docker Compose 啟動應用程式與隨附的 PostgreSQL。若已有 PostgreSQL，應用程式可透過 `DATABASE_URL` 連線。

### Docker Compose

安裝 Docker 與 Compose 外掛後，執行：

```bash
git clone https://github.com/es94111/AssetPilot.git
cd AssetPilot
APP_URL=https://你的網域 docker compose up -d
docker compose ps
docker compose exec postgres pg_isready -U assetpilot -d assetpilot
```

請將指令中的 `APP_URL` 換成實際的 HTTPS 網址，依下方指引設定反向代理。Compose 將網站連接埠綁定在主機的 loopback。純本機測試可改用 `ALLOWED_ORIGINS=http://localhost:3000 docker compose up -d`，並以相同的 `localhost` 網址開啟設定頁。正式部署請使用專用的資料庫帳號及密碼，並在 Compose 環境中同時設定 `POSTGRES_PASSWORD` 與相符的 `DATABASE_URL`。

### 首次部署與驗收

1. 使用 `docker compose logs assetpilot` 取得一次性初始化憑證，或事先設定 `SETUP_BOOTSTRAP_TOKEN`。
2. 開啟已設定來源的 `/setup`（純本機測試為 [http://localhost:3000/setup](http://localhost:3000/setup)）。輸入憑證、Email 和顯示名稱，再建立管理員 Passkey。
3. 完成後從 `/login` 使用 Passkey 登入，確認可進入儀表板。公開的 `/api/health` 可供程序存活探測，資料庫則用上面的 `pg_isready` 配合實際登入確認。

可參閱 [首次部署初始化](#首次部署初始化) 了解憑證有效期與復原選項。首次啟動產生的 `JWT_SECRET` 會寫入應用程式資料目錄的 `.env`。

### 使用既有 PostgreSQL

在 [Compose 設定](docker-compose.yml) 將 `DATABASE_URL` 指向應用容器可連線的 PostgreSQL，保留 `/app/data` 掛載，再啟動應用程式：

```bash
docker compose up -d --no-deps assetpilot
```

Synology NAS 可在 Container Manager 以相同 Compose 檔建立專案。若用圖形介面逐一新增容器，請在啟動 AssetPilot 前建立可連線的 PostgreSQL 服務，並將連線字串設為應用容器的 `DATABASE_URL`。

也可以改用 Supabase 作為 PostgreSQL 後端：`DATABASE_URL` 填 Transaction pooler（6543）、`DIRECT_URL` 填 Session pooler（5432），再以 `docker compose up -d --no-deps assetpilot` 只啟動應用程式。完整步驟、免費方案限制與資料搬移方式見 [Supabase 資料庫啟用指南](docs/supabase.md)。

### 容器維運指令

金鑰輪替與資料搬遷的指令已經在映像裡，直接在執行中的容器使用。它沿用容器的資料庫連線、設定與資料磁碟區，檔案路徑使用 `/app/data` 底下的絕對路徑。

```bash
docker compose exec assetpilot assetpilot rotate:key --purpose=api-token      # 只檢查，不修改資料
docker compose exec assetpilot assetpilot rootkek:openbao --status
docker compose exec assetpilot assetpilot migrate:export --output=/app/data/assetpilot.apm --generate-key
```

| 指令 | 用途 |
| ---- | ---- |
| `rotate:key` | 輪替用途金鑰，見[用途金鑰環啟用與輪換](#用途金鑰環啟用與輪換) |
| `rootkek:openbao` | 檢查或更新由 OpenBao 包裝的 Root KEK |
| `migrate:export`、`migrate:import` | 更換所有金鑰的加密搬遷包，匯入前的副本放在 `/app/data/backups` |
| `rotate-photo-master-key` | 沒有啟用金鑰環時更換 `PHOTO_MASTER_KEY` |
| `backup:seal` | 用備份公鑰把資料夾上鎖，給自己寫的備份工作使用，見 [Restic 備份](docs/restic-backup.md#替備份裡的密鑰上鎖) |
| `healthcheck` | 給 Docker 的健康檢查使用 |

映像裡沒有 shell、Node.js 與套件管理工具。要查看磁碟區的內容時，用另一個容器掛載：`docker run --rm -it --volumes-from assetpilot alpine`。

本機要匯出映像交付時，可先安裝 Trivy，再執行 `bash build-docker.sh`。通過高風險及嚴重漏洞掃描後會產生 `asset-manager.tar`。

### 健康檢查

映像內建健康檢查，每 30 秒詢問一次 `/api/health`，`docker compose ps` 會顯示 `healthy`。它只確認程式有回應。資料庫離線時仍是 `healthy`，需要登入的功能會回 503，資料庫恢復後自動恢復，不必重新啟動容器。Docker 不會因為健康檢查失敗就重新啟動容器，會這樣做的平台（例如 Swarm）也只在程式真的沒有回應時才重新啟動。

### 記憶體

閒置時約使用 20 MB。沒有設定上限也可以執行。要限制時建議給應用程式 1 GB，會用到「壓縮舊照片」處理超大圖片時給 2 GB。PostgreSQL 在另一個容器，另外計算。

| 容器上限 | 一般使用、Restic 備份 | 還原 20 萬筆交易的整庫備份 | 壓縮 1 億像素的舊照片 | 壓縮 2.68 億像素的舊照片 |
| ---- | ---- | ---- | ---- | ---- |
| 512 MB | 可以 | 可以，最高 392 MB | 可以，最高 463 MB | 容器被強制結束 |
| 1 GB | 可以 | 可以 | 可以 | 容器被強制結束 |
| 2 GB | 可以 | 可以 | 可以 | 可以，最高 1.5 GB |

壓縮舊照片是管理後台的批次功能，平常上傳照片不會用到這麼多記憶體。2.68 億像素是程式接受的最大尺寸，手機的 4,800 萬像素照片約需要 370 MB。

程式會讀取容器的上限，用到 75% 時開始積極回收記憶體，其餘留給備份工具。要自行指定時設定 `GOMEMLIMIT`。

`/tmp` 一定要能寫入。整庫備份、個人資料包和 Restic 都在這裡放暫存檔，Restic 備份約需要資料庫加上全部照片的兩倍空間。使用唯讀檔案系統時請掛載磁碟區，或用 `TMPDIR` 指定其他位置。掛載 tmpfs 會占用容器的記憶體，只適合很小的資料量。

### 自行建置

需要 Node.js 26.x（只用來建置網頁）與 Go 1.27.5。先準備 PostgreSQL，再將 `.env` 的 `DATABASE_URL` 指向該資料庫。

```bash
npm ci
cp .env.example .env
npm run build:web
(cd server && go build -o assetpilot ./cmd/assetpilot)
WEB_DIR=web-dist ALLOWED_ORIGINS=http://localhost:3000 ./server/assetpilot
```

請在專案的根目錄啟動，程式會讀取這裡的 `.env` 與 `changelog.json`。網頁資料夾用 `WEB_DIR` 指定，預設是 `web`，找不到就不會啟動。要使用 Restic 備份時，`PATH` 需要有 `restic` 與和資料庫相符的 `pg_dump`。

建置容器映像使用 `docker build -t assetpilot .`。

### 從 v7 升級到 v8

v8 換成全新的介面，資料庫結構、登入狀態與設定都不變，備份後換成新的映像就可以。

1. 按一次「立即備份」，再執行 `docker compose pull assetpilot` 與 `docker compose up -d`。
2. **先更新伺服器，再更新手機 App。** 新的 App 連到 v7 的伺服器時，首頁會說明伺服器還沒更新，記帳與其他頁面照常能用。舊的 App 可以繼續連 v8 的伺服器。
3. 需要時把映像換回 `es94111/assetpilot:7.0.1` 就能退回，v8 期間新增的資料都會保留。

### 從 v6 升級到 v7

v7 的伺服器改用 Go，資料庫結構、登入狀態、Passkey 與加密金鑰都不變，沿用同一個資料庫與資料磁碟區。API 維持相容，少數行為的改變列在[差異紀錄](server/PARITY.md)。

1. 先確認已經是 v6.18.0 以上的版本，並啟動過一次。更舊的版本要先更新到 v6.19.0，由它把資料庫升級完。更舊版本匯出的整庫備份也不能直接還原到 v7，要先用原本的版本還原再升級。由 SQLite 搬來的舊資料庫可以直接升級。資料庫結構不符時，v7 會停止並說明原因，不會自行修改。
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

6. 換成新版的 [docker-compose.yml](docker-compose.yml)，保留自己修改過的設定，再更新並確認狀態。Compose 可能提醒照片的磁碟區不是由它建立，可以略過。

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

### 同時執行多個副本

一般自架執行一個副本就夠，啟動不到一秒。登入用的一次性驗證碼、「剛確認過身分」的紀錄與匯入進度只存在各個副本的記憶體裡，執行兩個以上的副本時，反向代理要讓同一個人固定連到同一個副本（sticky session），否則登入與敏感操作會隨機失敗。排程、寄信、推播與備份由資料庫協調，不會重複執行。還原整庫備份時請先縮減成一個副本。

### 反向代理

AssetPilot 本身不需掛在 HTTPS 後即可運作，但要對外上線（尤其用 Google 登入）強烈建議用反向代理。三種常見選項任選一：

<details>
<summary><b>Nginx</b></summary>

```nginx
server {
    listen 443 ssl http2;
    server_name your-domain.com;

    ssl_certificate     /path/to/cert.pem;
    ssl_certificate_key /path/to/key.pem;

    client_max_body_size 10m;      # 預設的 1 MB 會擋下照片
    location ~ ^/api/(database/import|account/data-bundle)$ {
        client_max_body_size 201m; # 整庫還原與個人資料包
        proxy_read_timeout 600s;
        proxy_pass http://127.0.0.1:3000;
        proxy_set_header Host              $host;
        proxy_set_header X-Real-IP         $remote_addr;
        proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host              $host;
        proxy_set_header X-Real-IP         $remote_addr;
        proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

nginx 會先收完整個檔案再轉送，暫存位置（預設 `/var/cache/nginx`）至少要有 200 MB。與 AssetPilot 放在同一個 Docker 網路時，可以直接使用專案的 [nginx.conf](nginx.conf)。

要使用在管理後台上傳的憑證，請掛載 `assetpilot-data` 磁碟區，並替路徑加上引號，例如 `ssl_certificate "/data/SSL/Origin Certificates/server.pem";`。檔案只有擁有者可以讀取，nginx 要由 root 啟動（官方映像的預設）才讀得到。

</details>

<details>
<summary><b>Caddy（自動 HTTPS）</b></summary>

```
your-domain.com {
    reverse_proxy localhost:3000
}
```

Caddy 自動申請並續期 HTTPS 憑證，最省事。
</details>

<details>
<summary><b>Cloudflare Tunnel（可配 API Shield）</b></summary>

Cloudflare Tunnel 可作為反向代理。請設定 `TRUST_PROXY=cloudflare`，否則登入紀錄只會看到內部位址，所有人也會共用同一份請求次數上限。若另用 API Shield 驗證請求，請使用符合其 OpenAPI 3.0 語意的結構。專案提供的 [OpenAPI 3.2 契約](asset_openapi.yaml) 可作為編寫請求驗證結構的參考。[Cloudflare Schema Validation 規格](https://developers.cloudflare.com/api-shield/security/schema-validation/#specifications)
</details>

---

### 資料備份與還原

```bash
# 備份應用設定、SSL 憑證與本機照片（資料庫請用下面的加密備份）
docker run --rm --volumes-from assetpilot -v "$PWD":/backup alpine \
  tar czf /backup/assetpilot-backup.tar.gz -C /app data uploads

# 還原
docker compose stop assetpilot
docker run --rm --volumes-from assetpilot -v "$PWD":/backup alpine \
  tar xzf /backup/assetpilot-backup.tar.gz -C /app
docker compose start assetpilot
```

PostgreSQL 資料位於資料庫 volume。`assetpilot-data` 保存應用設定、SSL 憑證和管理頁還原時建立的加密回復副本。`assetpilot-uploads` 保存存在本機的交易照片。`assetpilot-tmp` 是備份時的暫存檔，可以隨時刪除。

超級管理員可在「設定 → 資料匯出／匯入」下載加密的 `.apb` 整庫備份，或上傳至 MEGA S4。備份時輸入並確認至少 16 個字元的密語，並與備份檔分開保管。還原時上傳同一份檔案並輸入原密語。舊版 AssetPilot `.sql` 也能還原，這時需設定密語來保護還原前建立的回復副本。

換機還原時一併準備原有應用金鑰，交易照片檔案需另行備份。從 MEGA S4 取回檔案、伺服器回復副本位置和上傳限制請見[整庫備份與還原手冊](docs/key-rotation-runbooks.md#整庫備份與還原)。

同一個設定頁也可啟用 [Restic 定期備份](docs/restic-backup.md)。它在 AssetPilot 容器內加密資料庫、應用資料與照片，存到 MEGA S4 的專用私有桶。預設每 6 小時備份，保留 14 天且至少保留 8 份成功快照。

**映像檔資訊**：[`es94111/assetpilot`](https://hub.docker.com/r/es94111/assetpilot) — 支援 `linux/amd64` + `linux/arm64`，內建健康檢查，以非 root 使用者（UID 1001）執行，不含 Node.js 與 shell。版本號可用 `docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}'` 查看。

---

## 環境變數

Docker 多數參數已有合理預設，只需關心「自動產生」與「功能選配」兩區塊。自行建置執行時請複製 `.env.example`。

| 變數 | 類別 | 說明 | 預設值 |
| ---- | ---- | ---- | ------ |
| `PORT` | 基本 | 伺服器埠號 | `3000` |
| `DATABASE_URL` | 基本 | PostgreSQL 連線字串 | — |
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
| `ASSETPILOT_MIGRATION_KEY` | 一次性搬遷 | 僅供 `migrate:export`／`migrate:import` 使用的 32-byte base64 搬遷包金鑰；建議改用權限受限的 `--key-file` | — |
| `RECOVERY_CODE_LEGACY_PEPPER` | 舊碼相容 | 僅驗證升級前 HMAC v1 復原碼；輪換 JWT 前填入舊金鑰，直到舊碼用完、撤銷或重新產生 | — |
| `NODE_EXTRA_CA_CERTS` | 選配 | 另外信任的 CA 憑證檔（PEM），用於自簽憑證的服務。Restic 不讀取這個變數，備份庫使用自簽憑證時，另以 `SSL_CERT_FILE` 指定包含系統憑證的完整檔案 | — |
| `GOMEMLIMIT` | 選配 | Go 開始積極回收記憶體的用量，例如 `768MiB`。容器有記憶體上限時自動設為上限的 75% | 自動 |
| `ENV_PATH` | 🔑 自動 | 自動產生金鑰的存放路徑 | `/app/data/.env` |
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

### 用途金鑰環啟用與輪換

此功能預設停用。使用預設 env provider 時，Root KEK 請用 `openssl rand -base64 32` 產生並放在部署平台的 Secret Manager；所有副本使用相同值，資料庫只保存用途金鑰的包裝值。使用 OpenBao provider 時則由 OpenBao 還原同一個 Root KEK。Keyring 啟用後，Root KEK 缺失、provider 不一致或來源不可用會讓服務 fail closed；切勿遺失或直接更換 Root KEK。

重新部署並更換所有金鑰時，請使用 `assetpilot migrate:export`／`assetpilot migrate:import` 的加密搬遷包（匯出時以舊金鑰解密、匯入時以新 keyring 重新加密）。新環境可選 env provider 的 `KEYRING_ROOT_KEK`，或 OpenBao provider 的 `KEYRING_ROOT_KEK_PROVIDER`、`OPENBAO_ADDR`、`OPENBAO_TOKEN`。管理員頁的 `.apb` 備份用於保留原有應用金鑰的災難復原。 使用 `.apm` 搬遷會保留已匯入的發票及品項設定，搬遷後由使用者在發票頁重新連線。流程見 [`docs/key-rotation-runbooks.md`](docs/key-rotation-runbooks.md#一次性金鑰遷移重新部署匯出匯入)。

首次啟用前先備份資料庫與相關 Secret，將支援 keyring 的版本部署到所有副本並確認舊版副本已退出，再設定 `KEYRING_ENABLE=true`。資料庫 `keyring_control.enabled` 是啟用後的權威狀態；各副本仍必須使用一致的 Root KEK provider 與設定（OpenBao 模式須指向同一 OpenBao Transit key）。

#### 使用 OpenBao Transit 自動輪換（選配）

OpenBao Transit 可自動輪換「包裝 Root KEK 的 Transit 金鑰版本」。AssetPilot 啟動時透過 Transit 解開資料庫中保存的 Root KEK 密文；Root KEK 明文及用途金鑰不會送往 Transit。**這不會自動輪換 AssetPilot 的 `jwt`、`api-token`、`photo` 用途金鑰**；用途金鑰仍由管理後台排程或 `assetpilot rotate:key` 管理。

先在 OpenBao 啟用 Transit、建立專用金鑰並設定自動輪換週期：

```sh
bao secrets enable transit # 僅首次啟用
bao write -f transit/keys/assetpilot-root-kek
bao write transit/keys/assetpilot-root-kek/config auto_rotate_period=2160h
```

再由管理者建立僅能操作該 Transit key 的 policy/token，並將以下設定透過部署平台 Secret Manager 提供：

```dotenv
KEYRING_ROOT_KEK_PROVIDER=openbao
OPENBAO_ADDR=https://openbao.internal:8200
OPENBAO_TOKEN=<專用 policy token>
OPENBAO_TRANSIT_KEY=assetpilot-root-kek # 可省略，預設值
KEYRING_ENABLE=true # 僅新資料庫首次啟用 keyring 時需要
```

OpenBao 模式不設定 `KEYRING_ROOT_KEK`。初次啟用前請先確認所有副本支援 keyring，且都使用相同 OpenBao、標準 `transit` mount 與具名 key；設定不一致會使服務無法解開資料庫中的密文並 fail closed。已由 env Root KEK 啟用 keyring 的既有資料庫不可直接切換成 OpenBao，否則用途金鑰可能無法解包；請先依一次性搬遷流程匯出，再在全新資料庫以 OpenBao 設定匯入。`OPENBAO_TOKEN` 不會由應用程式續期，請確保每次部署及 CLI 操作時有效。

OpenBao 的 `auto_rotate_period` 會保留舊版本供解密。若要把資料庫內保存的 Root KEK 密文更新成最新 Transit 版本，可在輪換後執行 `docker compose exec assetpilot assetpilot rootkek:openbao --rewrap`；此操作只重新包裝同一個 Root KEK，不會輪換用途金鑰。同一個指令改用 `--status` 可檢查 provider 狀態與連線。不要在 rewrap、備份與還原驗證前提高 Transit key 的 `min_decryption_version`，也不要刪除仍被資料庫或備份引用的 Transit key。

完整 least-privilege policy、診斷與復原步驟見 [`docs/key-rotation-runbooks.md`](docs/key-rotation-runbooks.md#openbao-root-kek-provider選用)。

手動輪換範例（用途：`jwt`、`api-token`、`photo`）：

```sh
# 預設 dry-run，只顯示 active kid 與待處理數，不修改資料
docker compose exec assetpilot assetpilot rotate:key --purpose=api-token

# 建立 pending key（需先有可還原的 DB 與 Root KEK 備份）
docker compose exec assetpilot assetpilot rotate:key --prepare --purpose=api-token --confirm-backup

# 啟用並批次重加密；此確認是操作者聲明，不是即時副本健康檢查
docker compose exec assetpilot assetpilot rotate:key --activate --rotation=<rotation-id> --confirm-backup --confirm-all-instances-ready

# 暫停或程序中斷後續跑
docker compose exec assetpilot assetpilot rotate:key --resume --rotation=<rotation-id> --confirm-backup

# 回滾 active key 指標；已重加密資料仍由 previous key 解密，不會反向重加密
docker compose exec assetpilot assetpilot rotate:key --rollback --rotation=<rotation-id> --confirm-backup
```

`--apply` 可合併建立 pending、啟用與批次重加密。輪換工具不會退役或銷毀舊 key；回滾後也不得刪除仍被資料或備份引用的 previous key。JWT 輪換仍需依 Token 有效期限及舊 Token 相容策略評估。

### 管理後台自動輪換

Keyring 啟用後，可在「設定 → 管理後台 → 金鑰輪替」為各用途設定 1–3650 天的週期、設定預期副本數，並暫停或恢復排程。排程預設停用；啟用任一用途前，管理員必須確認資料庫備份已設定並測試。這是管理員確認，不是系統即時驗證備份健康狀態。

每個副本會定期回報心跳，並針對 pending key 執行自我測試；所有近期副本均通過 readiness 且數量達預期值後才會切換金鑰。副本不足或安全檢查失敗時不會啟用金鑰，排程會暫停並在管理後台及伺服器日誌顯示狀態；短暫錯誤最多重試三次。舊 key 不會自動銷毀，須由管理員在確認資料、備份和匯出不再依賴它之後另行處理。外部通知尚未設定，請定期檢查管理後台與伺服器日誌。

第三方外部憑證與 PostgreSQL 登入憑證採人工輪換，不由此排程管理；操作步驟請參閱[第三方憑證輪換 Runbook](docs/key-rotation-runbooks.md)。

---

## 認證機制

Web 與行動 App 可使用 Passkey 或已啟用的 Google 登入。iOS 與 Web 也支援使用 Apple 登入。首次部署由 `/setup` 建立管理員，既有實例依系統設定處理新帳號。

### 首次部署初始化

全新實例（使用者數為 0 且尚未初始化）不需設定 Google OAuth 即可完成首次部署：

1. 啟動服務後，於啟動日誌取得一次性初始化憑證（或以 `SETUP_BOOTSTRAP_TOKEN` 指定，至少 32 字元；僅儲存雜湊與到期時間，預設 24 小時有效）。
2. 開啟 `/setup`（未登入時 `/login` 會自動導向），輸入憑證、管理員 Email 與顯示名稱後註冊 Passkey（需使用者驗證）。
3. 建立管理員、Passkey、預設資料與憑證消耗在單一資料庫交易內完成，並發請求僅一者成功；失敗不留殘餘資料，可重試。
4. 初始化完成後 `/setup` 與 `/api/setup/*` 永久關閉（即使日後刪除所有使用者）；既有實例升級後視為已初始化。
5. 失敗嘗試受到每 IP／全域節流，且事件寫入稽核紀錄。請於完成後新增備用 Passkey 或復原碼。

API：`GET /api/setup/status`、`POST /api/setup/passkey/challenge`、`POST /api/setup/passkey/register`。

### Google SSO（建議）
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

---

## 功能總覽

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


### 手機 App 通知

信用卡結帳、預算超標與股利發放時，通知打開過「設定 → 手機通知」的手機。Android 經過 Google 的 FCM，iPhone 由伺服器直接送到 Apple 的 APNs。通知只說明是哪一類的事，不含金額、帳戶、分類或股票名稱。兩個平台可以只設定一個。

設定寫在 `docker-compose.yml` 旁邊的 `.env`，每個值一行，改完執行 `docker compose up -d` 重新啟動。從舊版更新的人要先換成新版的 `docker-compose.yml`，或把裡面 `FCM_`、`APNS_` 開頭的幾行加進自己的檔案。有多個執行個體時，每一個都要設定相同的值。

金鑰檔有好幾行，先轉成一行的 Base64：

```bash
base64 < 金鑰檔 | tr -d '\n'
```

Windows 用 PowerShell：

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path '金鑰檔')))
```

**Android**

1. 在 [Firebase 主控台](https://console.firebase.google.com/)建立專案（Analytics 可以關掉），加入 Android App，套件名稱填 `com.assetpilot.assetpilot`。
2. 下載 `google-services.json`，把 `mobilesdk_app_id` 填進 `FCM_APP_ID`，`current_key` 填進 `FCM_API_KEY`。檔案不用放進專案。
3. 在 [Google Cloud 主控台](https://console.cloud.google.com/iam-admin/serviceaccounts)選同一個專案，建立服務帳戶，角色選「Firebase Cloud Messaging API 管理員」，再建立 JSON 金鑰。
4. 用上面的指令把 JSON 金鑰檔轉成 Base64，填進 `FCM_SERVICE_ACCOUNT`。

設定由網站交給 App，所以自己架站的人可以用自己的 Firebase 專案，不用重新編譯 App。

**iPhone**

1. 在 [Apple Developer](https://developer.apple.com/account/resources/identifiers/list) 打開主 App 的 Identifier，勾選 Push Notifications。要先完成這一步，含通知功能的 App 才能簽署。
2. 在 Keys 建立一把勾選 APNs 的金鑰，環境要包含 Production。只選 Sandbox 的金鑰不能通知從 App Store 或 TestFlight 安裝的 App，建立後也不能改。`.p8` 只能下載一次，請存進密碼管理器。
3. 用上面的指令把 `.p8` 轉成 Base64，填進 `APNS_KEY`，Key ID 與 Team ID 填進 `APNS_KEY_ID` 與 `APNS_TEAM_ID`。

APNs 金鑰屬於發行 App 的開發者帳號，用 App Store 版本連到自己網站的人不能通知 iPhone，可以改用加到主畫面的網頁版通知。

### iPhone 手機通知自動記帳

1. 在伺服器設定 `NOTIFICATION_AI_SETTINGS_KEY`。以超級管理員開啟 Web **設定 → 管理後台 → 通知辨識**，填入 OpenAI 相容的公開 HTTPS Base URL 或完整 `/chat/completions` 網址、API Key 和模型名稱。畫面預填 Gemini 官方相容端點與 `gemini-3.5-flash-lite`，請使用已開啟計費的 Gemini 專案。 [Gemini 相容 API](https://ai.google.dev/gemini-api/docs/openai) · [Gemini 資料使用條款](https://ai.google.dev/gemini-api/terms)
2. 儲存後用「測試連線」驗證合成消費通知。後端預設關閉，完成 App 端驗收後再開放使用。更換網址時重新輸入 Key。更換網址或模型後，iPhone 會要求重新同意。
3. 在 iOS 27 或更新版本的 iPhone 開啟 **更多 → 設定與說明 → 設定 → 手機通知自動記帳**，確認辨識服務資料後啟用。在捷徑加入「收到通知」自動化和 AssetPilot 的「從通知建立記帳草稿」動作，設定來源及通知變數。已首次解鎖的 iPhone 可在允許鎖定時執行後由捷徑呼叫背景動作。 [Apple 通知觸發器](https://support.apple.com/en-us/guide/shortcuts/apd932ff833f/10.0/ios/27)
4. 付款後在 **記帳 → 草稿 → 通知草稿** 核對幣別、金額、日期、商家及帳戶，於個人帳本確認入帳。草稿加密留在接收通知的 iPhone。若離線或遇到供應商限流，App 在前景連線時會到期重試。下次開啟 App 或執行捷徑也會處理等待重試的通知及清除逾期文字。

來源清單顯示 App 名稱與驗證狀態。Google 錢包的感應付款與 Samsung Pay 無法在 iPhone 上直接提供付款 App 通知，可選擇會發送消費通知的發卡銀行 App。 [Google 錢包](https://support.google.com/wallet/answer/12059331?hl=en) · [Samsung Wallet](https://www.samsung.com/tw/samsung-pay/supported-devices/)

辨識契約、授權、餘額和交易重送由 `server/internal/notices` 的測試驗證。實機驗收項目列於 [iOS 發布檢查表](docs/ios-release-checklist.md#4-隱私與合規)。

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

### PWA 與離線記帳

- **可安裝**：附 Web App Manifest 與安裝提示，加到主畫面後以 standalone 模式開啟
- **離線可用**：Service Worker 快取靜態資源（manifest、圖示、字型、Next chunk），離線時開啟 `/offline` 說明頁；**絕不快取 API 回應或已登入頁面**，避免在共用裝置外洩財務畫面
- **離線記帳**：先載入交易畫面。離線新增的收支／轉帳存入依登入者分隔的本機佇列（localStorage），恢復連線後自動送出；切換帳號時清除前一位使用者未同步資料，且寫入後會回讀驗證，儲存空間不可用時明確提示而不謊稱已保存
- **同步衝突策略**：每筆離線交易帶 client 產生的 `clientRef`，伺服器以 `(user_id, client_ref)` 唯一索引去重——重送不產生重複交易（伺服器為最後寫入權威）；可重試錯誤（離線／5xx／429）以指數退避重試，不可重試錯誤（4xx 驗證失敗）標記失敗並提示使用者選擇「重試」或「捨棄」

### 股票投資

- **持股總覽**：即時市值、未實現損益、整體報酬率、三段策略抓股價（盤中即時／盤後收盤／備援）
- **股價自動更新**：交易時段自動抓 TWSE／TPEx 最新價寫回現價；跨使用者去重、管理員可調整間隔
- **股票交易**：手續費（0.1425%，最低 20 元）／證交稅（0.3%／ETF 權證 0.1%）自動計算可手動覆寫
- **股利紀錄**：TWSE 除權息自動同步；現金股利對應入款交易帳戶反查
- **實現損益**：FIFO 全精度（decimal.js）逐筆計算、今年／總損益彙總、賣出鏈式約束驗證
- **定期定額**：遇 TWSE 休市日自動順延、歷史收盤價回填、idempotency 保證
- **下市標記**：凍結最後價格，後續查價自動跳過
- **美股支援**：支援美股小數股數

### 統計與排程

- **報表**：花在哪裡、每天或每月花多少，和前一段同樣長的期間比，並寫出主要差在哪一類；點分類或日期就能看是哪幾筆。網頁另有收支熱力圖與年度月表
- **定期寄送報表**：每天、每週或每月寄到自己的信箱，時間到了就寄。每月可選 1–28 日或最後一天。主要寄信通道無法使用時，會採用已設定的備援

### AI 助理整合（MCP）

[遠端 MCP 操作手冊](docs/mcp-tools.md)列出 17 個查詢與 3 個選用的寫入工具，包含每項工具的參數、範例和錯誤處理。既有的讀取授權也能查詢標籤、儲蓄目標及還款計畫。需要維護更多帳本資料時，支援本機程式的用戶端可以改用[本機 MCP 轉接器](docs/ledger-api.md)，依 API Token 權限提供最多 133 個工具。下列權限開關適用於遠端連線。

- **MCP OAuth 2.1**：在 ChatGPT、Claude 等工具輸入 `https://<你的網域>/api/mcp`，透過瀏覽器登入 AssetPilot、確認權限並完成連線；完整支援 PKCE S256、rotating refresh token
- **AI 記帳寫入**（可選）：在個別憑證開啟允許建立後，AI 可使用 `create_transaction` 或 `create_credit_card_repayment`。開啟允許更新備註則可使用 `update_transaction_note`。工具沒有刪除權限。
- **逐憑證權限**：寫入能力預設關閉，在「設定 → AI 工具」逐一開關，也可以在這裡中斷連線
- **AI 標記與還原**：交易列表為 AI 建立的交易顯示徽章，可一鍵還原

> 正式環境啟用 MCP OAuth 前，務必將 `APP_URL` 設為對外 HTTPS origin。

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

下列指令使用已設定的網站網址與 AssetPilot API Token 環境變數，查詢未綁定發票。

```bash
curl -fsS "$ASSETPILOT_URL/api/v1/invoices?bindingStatus=unlinked" \
  -H "Authorization: Bearer $ASSETPILOT_API_TOKEN"
```

### API Token 與 Webhook（第三方自動化整合）

先用[操作手冊](docs/ledger-api.md)查詢權限和帳本，再查[150 個公開操作與網頁對照表](docs/api-index.md)和 [OpenAPI 欄位規格](asset_openapi.yaml)。既有 37 個操作保留原有權限。新增的 113 個帳本操作使用 `/api/v1/ledger/`，須另外選取對應權限。v8.1.0 起提供。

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

### 資料治理

- **CSV 匯出**：交易／分類／股票交易／股利紀錄；純伺服器端 stream + UTF-8 BOM + Formula Injection 防護
- **Excel 匯出**：同一組匯出端點加上 `?format=xlsx`，欄位標題、日期與數字（金額）為正確型別，沿用 Formula Injection 防護；伺服器以 `xlsx-stream-writer` 逐列串流產生、資料庫以固定 1,000 列 keyset 分頁；支援 File System Access API 的瀏覽器直接串流寫檔，其他瀏覽器使用 Blob 下載
- **CSV 匯入**：互斥鎖（重入回 409）+ 全 DB transaction 原子化 + 進度回饋
- **整檔備份／還原**：下載加密 `.apb` 或上傳至 MEGA S4，支援還原 `.apb` 與舊版 `.sql`，還原前的加密副本保留最多 5 份／90 天
- **稽核日誌**：管理員與使用者分開檢視；過濾、CSV 匯出、清空、保留天數設定
- **交易照片附件**：最多 5 張、本機或 S3 儲存、讀取一律走登入授權 API

### 系統管理

- **使用者管理**：管理員可開關外部服務註冊、設定 Email 白名單、IP 白名單
- **登入稽核**：時間、IP、國家、方式、成功／失敗
- **API 使用與授權頁**：動態列出所有外部 API 來源、配額、合規授權字樣

---

## 使用指南

### 使用教學

第一次登入不會跳出整頁的教學，首頁最上面有一張會動的卡片，一次只帶你做一步：

1. **記下第一筆**　卡片先演一次怎麼記，按「記第一筆」就能打開真的表單。
2. **把首頁準備好**　填這個月想花多少、現在有多少錢，再加上每個月固定要付的。在卡片上直接填，做完的會自己打勾，中途離開或換手機都能接著做。
3. **好久沒記**　隔了 30 天以上才回來，會告訴你上次記到哪一天，可以從今天接著記，或匯入漏掉的紀錄。

記過第一筆以後，卡片可以按「收起來」，換裝置也不會再出現。

想查某個功能怎麼用，打開「使用教學」：

- **電腦網頁**　從側欄的帳號選單開啟「使用教學」。手機網頁或 App 從「更多」找到「使用教學」。
- **找功能**　輸入「發票」、「轉帳」或「定期定額」。每課列出網頁和 App 的入口、三個步驟與確認結果，每一步都有動畫，可以暫停、重播或直接看某一步。一般使用者可看 50 課，管理員另有 10 課。
- **稍後繼續**　「標為已學」的進度依帳號留在目前的瀏覽器或裝置。換裝置時各自記錄。開啟系統的「減少動態效果」可直接查看示範結果。

教學文字在 [共用課表](shared/guide/lessons.json)，動畫的劇本在 [scenes.json](shared/guide/scenes.json)，首頁卡片的動畫在 [cards.json](shared/guide/cards.json)，網頁和 App 用同一份。修改後執行 `npm run app:content` 更新 App 的離線版本，`npm run check:i18n` 會確認兩端一致。

### 首次使用

1. 全新實例請依 [首次部署初始化](#首次部署初始化) 建立管理員 Passkey。
2. 使用此 Passkey 登入，並在設定選擇需要的第三方登入整合。
3. 系統會初始化個人帳本的預設分類及帳戶。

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
| `/finance/categories`, `/finance/tags` | 分類、標籤
| `/stocks/portfolio`, `/stocks/transactions`, `/stocks/dividends`, `/stocks/realized`, `/stocks/performance`, `/stocks/settings` | 持股、交易、股利、損益、績效、定期定額 |
| `/settings`, `/settings/account`, `/settings/notifications`, `/settings/ledgers`, `/settings/export` | 設定總覽、帳號、通知、共用帳本、匯入匯出 |
| `/settings/mcp`, `/settings/api-integration` | AI 工具、API 與 Webhook |
| `/settings/admin` | 管理後台，只有管理員看得到 |
| `/api-credits` | API 使用與授權 |

### 信用卡繳費

使用信用卡消費時記為「**支出**」+ 信用卡帳戶（餘額負數＝真實負債）。繳費時選「**轉帳**」，從銀行轉到信用卡帳戶即可沖銷負債，不重複計算為支出。

### CSV 匯出欄位

匯出頁可選擇 CSV 或 Excel（.xlsx）；兩種格式欄位一致，Excel 版本的金額、股數與日期為原生數值／日期型別。

| 類型 | 欄位 |
| ---- | ---- |
| 交易記錄 | 日期、類型、金額、幣別、分類、帳戶、備註 |
| 分類 | 父分類／子分類、類型、顏色 |
| 股票交易 | 日期、代號、名稱、類型、股數、成交價、手續費、交易稅、帳戶、備註 |
| 股利紀錄 | 日期、代號、名稱、現金股利、股票股利、備註 |

---

## 安全性

| 機制 | 說明 |
| ---- | ---- |
| 整庫備份加密 | AES-256-GCM，使用 scrypt 從備份密語衍生金鑰 |
| 登入 | Passkey 與 Google 登入 |
| 內容輸出 | Web 介面使用 React 文字轉義，匯出與寄信各自處理輸出格式 |
| 安全標頭 | HSTS、X-Content-Type-Options、Referrer-Policy |
| CSP | 限制 inline script 與外部資源來源；`worker-src 'self'`／`manifest-src 'self'` 供 PWA 使用 |
| Service Worker | 僅快取公開靜態資源；不快取 API 回應與已登入頁面 |
| 速率限制 | 登入、Passkey 與部分公開 API 依端點設定請求上限 |
| OAuth 防 CSRF | Google 使用一次性 state 與交易綁定 |
| MCP OAuth 2.1 | PKCE S256、精確 redirect URI、short-lived token、refresh rotation、token 僅存 SHA-256 |
| API Token | 明文僅回傳一次、僅存 SHA-256 雜湊、逐 Token scope、停用帳號立即失效 |
| Webhook | 僅接受公開 HTTPS 目標（防 SSRF）、HMAC-SHA256 簽章附時間戳、密鑰 AES-256-GCM 加密儲存、指數退避重試 |
| `?next=` 防護 | 相對路徑白名單、拒 protocol-relative、拒 `://`、pathname 必須命中前端 ROUTES 表 |
| 路徑遊走偵測 | catch-all 偵測 `..`／`%2e%2e`／`%252e%252e`，寫稽核日誌 |
| Formula Injection 防護 | CSV 匯出對以 `=` `+` `-` `@` 開頭欄位前置撇號；Excel 匯出同樣前置撇號並套用文字格式（`@`），確保不會被當成公式執行 |
| SRI | 外部 CDN 腳本完整性驗證 |
| 登入稽核 | 記錄時間、IP、國家、方式；管理員可查失敗嘗試與帳號鎖定狀態 |

---

## 外部 API 來源

| 服務 | 用途 |
| ---- | ---- |
| TWSE OpenAPI、TPEx | 臺股股價及相關公開市場資料 |
| Yahoo Finance | 美股報價及股利資料 |
| exchangerate-api.com | 公開匯率 |
| Google Identity Services | 已啟用的第三方登入與帳號綁定 |
| IPinfo | 使用登入來源 IP 查詢國家或地區 |
| SMTP | 排程信件／系統通知 |
| Resend | 排程信件／系統通知 |
| MEGA S4 Object Storage | 管理員加密 PostgreSQL 備份的 S3 相容目的地 |
| 發票存摺 MCP | 依使用者授權唯讀同步電子發票及品項 |

主要整合與供應商連結列於 `/api-credits`。資料分享及其他選用服務詳見 `/privacy`。

---

## 開發

網頁在 `app/`、`components/`、`lib/`（Next.js，只匯出靜態檔），伺服器在 `server/`（Go）。正式環境只執行 Go。

需要 Node.js 26、`server/go.mod` 指定的 Go，以及 PostgreSQL 17。先準備資料庫，再把 `.env` 的 `DATABASE_URL` 指向它。

```bash
npm ci
cp .env.example .env
npm run dev        # http://localhost:3000，改網頁立刻更新，/api 轉給 Go（3001）
```

| 指令 | 用途 |
| ---- | ---- |
| `npm run dev` | Next.js 開發伺服器加上 Go。改 Go 之後要重新執行。登入檢查與舊網址轉址由 Go 處理，這個模式看不到 |
| `npm run build` | 型別檢查並匯出靜態網頁到 `web-dist` |
| `npm start` | 編譯 Go 並送出 `web-dist`，和正式環境相同。Windows 可以直接執行 `start.bat` |
| `npm test` | 瀏覽器端程式的單元測試與 i18n 檢查 |
| `npm run test:e2e` | [瀏覽器測試](tests/e2e/README.md) |
| `cd server && go test ./...` | [伺服器測試](server/README.md)，需要先執行 `npm run reference` 取得比對用的舊版 Node 程式 |

---

## 專案治理

目前公開規格與維護紀錄可在下列位置查閱：

- [軟體需求規格與歷史版本](SRS.md)
- [API 契約](asset_openapi.yaml)：操作清單、參數名稱與 Go 登記的路由由 `TestDocumentMatchesRoutes`（`server/internal/routes`）雙向核對，PR CI 的 Go 測試會執行。新增、移除或改名端點時須同步更新契約，否則檢查失敗。
- [版本更新紀錄](changelog.json)
- [GitHub 議題](https://github.com/es94111/AssetPilot/issues)

---

## 授權

[GNU AGPL v3](LICENSE)

> AGPL v3 第 13 條要求，若您修改本程式且使用者可透過網路與修改版互動，須讓這些使用者可免費從網路取得該版本的對應原始碼。完整條件以授權原文為準。
