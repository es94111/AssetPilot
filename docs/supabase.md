# Supabase 資料庫啟用指南

AssetPilot 預設使用 Docker Compose 隨附的 PostgreSQL。本指南說明如何改用
Supabase 作為「可選」的 PostgreSQL 後端：Supabase 只是另一台託管
PostgreSQL，應用程式的資料表、啟動時 schema 檢查與所有 SQL 都不需更動，
本機流程也不受影響。

| 用途 | 環境變數 | Supabase 連線 |
| --- | --- | --- |
| 應用程式執行期查詢 | `DATABASE_URL` | Transaction pooler（port 6543） |
| 還原鎖、SQLite 匯入、金鑰輪替等固定單一連線的工作 | `DIRECT_URL` | Session pooler（port 5432） |

相關實作：`lib/postgresConnection.ts`（連線字串解析、TLS 與 pool 設定，
單一事實來源）、`lib/postgresRuntime.ts` + `lib/pgSyncWorker.cjs`（執行期
連線池）、`lib/databaseBackups.ts` / `lib/postgresMigration.ts` /
`tools/rotate-photo-master-key.ts`（維護連線，優先走 `DIRECT_URL`）。

## 前提與免費方案限制

- 需要一個 Supabase 帳號與專案（PostgreSQL 資料庫）。
- 免費方案限制（以 Supabase 官方定價頁為準，方案可能調整）：
  - 最多 **2 個 active 專案**（暫停中的專案不計）。
  - 每個專案資料庫上限 **500 MB**。AssetPilot 是個人資產管理，正常使用
    遠低於此，但匯入大量歷史資料前請先看 Dashboard 的 database size。
  - 專案約 **1 週無活動會自動暫停**，下次連線時需等待喚醒（或手動在
    Dashboard 恢復），第一個請求可能逾時，重試即可。
  - **無自動備份**（無 downloadable backups / point-in-time recovery）；
    請定期使用 AssetPilot 內建的加密資料庫備份功能自行備份。
- 本專案只使用 Supabase 的 Postgres 資料庫功能，**不使用** Supabase
  Auth、Storage 或 Realtime：登入認證（Passkey / Google / Apple）、照片
  儲存（本機或 S3 相容儲存）都維持原設計。

## 1. 建立 Supabase 專案

1. 登入 Supabase Dashboard，建立 Organization（免費方案）與新 Project。
2. 設定一組強密碼（Database password）並妥善保存於密碼管理器 / secret store。
3. 選擇離使用者較近的 Region（例如 Northeast Asia (Tokyo)）。
4. 等待專案完成佈建。

## 2. 取得連線字串並設定 env

在 Supabase Dashboard 進入該 Project → **Connect**，取得兩條連線字串：

- **Transaction pooler**（port `6543`）→ 填入 `DATABASE_URL`，並確認帶有
  `pgbouncer=true&sslmode=require`：

  ```env
  DATABASE_URL="postgresql://postgres.<project-ref>:<password>@aws-0-<region>.pooler.supabase.com:6543/postgres?pgbouncer=true&sslmode=require"
  ```

- **Session pooler**（port `5432`）→ 填入 `DIRECT_URL`：

  ```env
  DIRECT_URL="postgresql://postgres.<project-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres?sslmode=require"
  ```

說明：

- 程式啟動時會自動辨識 Supabase 主機：字串沒有 `sslmode` 時自動啟用
  TLS；`pgbouncer=true` 會先被移除再交給 node-postgres（該參數是給
  Prisma 的提示，node-postgres 送出會被伺服器拒絕）。
- Transaction pooler 下執行期 pool 上限預設 10，可用
  `DATABASE_POOL_MAX` 覆寫。
- 資料庫還原鎖（`pg_try_advisory_xact_lock` 需在同一連線持有到還原
  結束）、SQLite → PostgreSQL 匯入（單一長交易）與照片金鑰輪替工具
  會自動優先使用 `DIRECT_URL`，不會誤走 transaction pooler。
- 本機 Docker 開發時，將 `DIRECT_URL` 留空（或不設定）即可，行為與
  原本完全相同。

## 3. 啟動並套用 schema

AssetPilot 沒有獨立的 migration 指令：應用程式啟動時會自動執行
冪等的 schema 建立／檢查（`CREATE TABLE IF NOT EXISTS` 等），因此只要
env 設定正確，第一次啟動就會在 Supabase 上把資料表建好，不需額外步驟。

Docker Compose 只起 app（不起隨附的 PostgreSQL）：

```bash
DATABASE_URL="postgresql://...pooler.supabase.com:6543/postgres?pgbouncer=true&sslmode=require" \
DIRECT_URL="postgresql://...pooler.supabase.com:5432/postgres?sslmode=require" \
APP_URL=https://你的網域 \
docker compose up -d --no-deps assetpilot
```

`--no-deps` 是必要的：app 的 `depends_on` 仍列有本機 `postgres` 服務。
啟動後依 README 的「首次部署與驗收」流程建立管理員並登入確認。

用 Node.js 直接執行時同理：把 `.env` 的 `DATABASE_URL` / `DIRECT_URL`
換成上面兩條字串後 `npm run build && npm start` 即可。

## 4. 搬移既有資料（選用）

從本機 PostgreSQL 搬到 Supabase 有兩條路：

**A. 使用 AssetPilot 內建備份（建議）**：在舊環境以管理員身分匯出加密
資料庫備份，在新環境（已指向 Supabase）匯入還原。還原流程會自動走
`DIRECT_URL`。

**B. 使用 pg_dump / pg_restore**：兩端都應走一般（session）連線，
Supabase 端使用 `DIRECT_URL`：

```bash
# 匯出（本機 docker-compose PostgreSQL）
pg_dump "postgres://assetpilot:<password>@localhost:5432/assetpilot" \
  --format=custom --no-owner --no-privileges --file=assetpilot.dump

# 匯入（Supabase，目的地必須是尚未啟動 app 的空資料庫，理由見下方注意）
pg_restore --no-owner --no-privileges --exit-on-error \
  --dbname "$DIRECT_URL" assetpilot.dump
```

> ⚠️ **不要先啟動 app 再匯入**：app 首次啟動不只建表，還會寫入
> `keyring_control`、`system_settings` 等單例設定列；之後再做完整
> `pg_restore` 會撞到既有物件與主鍵重複，而且 pg_restore 預設遇錯
> 繼續，最後可能留下「一半來源資料、一半新設定」的資料庫。正確順序
> 是先匯入（dump 本身含 schema 與資料）、成功後再啟動 app，app 的
> 啟動檢查是冪等的，會補上 dump 之後新增的資料表。若目的地已經被
> app 初始化過，請在 app 停止的狀態下改用
> `pg_restore --clean --if-exists --exit-on-error ...`，或直接刪除並
> 重建該 Supabase 專案後再匯入。

注意：搬移前請先停止 app 寫入，避免匯出期間資料不一致；搬移後抽查
帳戶、交易筆數與登入功能是否正常，再切換正式流量。舊 SQLite 資料庫的
自動匯入（`POSTGRES_MIGRATION_*` 流程）同樣會優先走 `DIRECT_URL`。

## 注意事項

- **Transaction pooler 的限制**：transaction 模式下連線在每個交易結束
  後歸還，**不支援 session 等級的功能**（session advisory lock、
  `LISTEN/NOTIFY`、session 暫存表）。本專案已查核：所有 advisory lock
  都是 transaction 等級的 `pg_advisory_xact_lock` / 
  `pg_try_advisory_xact_lock`，交易由專用連線持有，未使用上述
  session 功能，與 transaction pooler 相容；需要跨越整個操作持有
  連線的工作則改走 `DIRECT_URL`（見上）。
- **`DIRECT_URL` 請勿指向 6543**：還原、匯入與輪替必須走 session /
  direct 連線（5432）；指向 transaction pooler 可能導致鎖或長交易
  行為異常。
- 資料庫超過 500 MB 時，免費方案可能將資料庫切為唯讀；請監控
  Dashboard 的 database size，接近上限時清資料或升級方案。
- 專案自動暫停後，第一個連線會觸發喚醒並可能逾時；長時間無人使用
  的部署請預期冷啟動延遲，AssetPilot 本身已有資料庫重連重試機制。
- 連線字串含資料庫密碼，只放 env / secret store，不要寫入版控；
  Supabase 的 `service_role` key 與本整合無關，不需要設定。

## 切回本機 PostgreSQL

1. 將 `.env`（或部署環境）的 `DATABASE_URL` 改回本機連線字串
   （見 `.env.example` 預設值），並將 `DIRECT_URL` 清空。
2. 用平常的 `docker compose up -d` 啟動（含隨附 PostgreSQL）。
3. 如需把 Supabase 上的資料搬回來，反向執行第 4 節的 pg_dump /
   pg_restore，或使用內建備份匯出／還原即可。
