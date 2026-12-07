# Restic 定期備份與還原

AssetPilot 在原本的容器內執行 Restic。超級管理員可在「設定 → 資料匯出／匯入」查看執行結果、調整備份條件和手動啟動。預設時段是臺北時間 00:00、06:00、12:00、18:00。保留最近 14 天的所有成功快照，並至少保留最新 8 份。

## 首次設定

1. 在 MEGA S4 建立專用私有桶與受它限制的金鑰，確認可列出、讀取、寫入、刪除 Restic 物件。保留政策由 Restic 管理。整桶或前綴的到期清除規則會破壞快照共用的物件。
2. 將 `.env.example` 的 `ASSETPILOT_RESTIC_*` 變數放入 Coolify 的執行期設定。備份庫的密語、端點、簽名區域和存取金鑰另存到密碼管理器。Supabase 的 `DIRECT_URL` 使用 Session pooler 或直連，並沿用正式環境的 TLS 驗證設定。資料庫備份涵蓋 AssetPilot 使用的 `public` schema。
3. 在可信的維運終端，以相同的 S4 憑證設定 `AWS_ACCESS_KEY_ID`、`AWS_SECRET_ACCESS_KEY`、`AWS_DEFAULT_REGION` 和 `RESTIC_PASSWORD`。令 `RESTIC_REPOSITORY` 指向 `s3:https://<端點>/<私有桶>/assetpilot`，執行 `restic -o s3.bucket-lookup=path init`。既有備份庫以 `snapshots` 確認，沿用原密語。
4. 按「立即備份」，讀回成功的快照並完成一次隔離還原，再啟用自動備份。歷來確認找不到原檔或金鑰的附件，可用 `ASSETPILOT_RESTIC_KNOWN_GAPS` 記下附件 ID 與 `missing_file` 或 `decrypt_failed`。只涵蓋逐筆查明的舊缺件，備份清單會保留缺件紀錄。新的缺件或讀取錯誤會讓該次備份失敗，上一份成功快照仍可用。

## 隔離還原

1. 用備份庫憑證執行 `restic snapshots --host assetpilot --tag assetpilot-verified`，選擇完整快照 ID。執行 `restic restore <ID> --target <新建的私人目錄> --verify`。在還原目錄下找出 `manifest.json` 與同層資料檔。
2. 用 `manifest.json` 核對 `database.dump` 和附件原檔的 SHA-256。標準 PostgreSQL 已含 `public` schema，以 `pg_restore --list` 產生還原清單，略過 `SCHEMA - public` 這一筆，再以 PostgreSQL 17 的 `pg_restore` 匯入空的隔離資料庫。Supabase 作為還原目標時，匯入前先停用 Data API，依部署設定重設應用角色權限。驗證資料表的公開存取權限後再開放流量。
3. 將 `data/` 還原到應用磁碟區。從 `deployment.json` 取回原應用設定和解密金鑰，另設定隔離資料庫與照片桶。用 OpenBao 保存根金鑰的部署，還原時也要使用原本可用的 Transit 金鑰。若清單包含 `external-ssl/`，按記錄的 `sslRoot` 還原該目錄。
4. 依清單把本機附件放回照片根目錄下的 `localPath`，把 S3 附件以原 `objectKey` 上傳到隔離照片桶並核對雜湊。若照片桶或端點變更，依清單中的附件 ID、原桶與物件鍵，在目標資料庫更新 `transaction_attachments` 的 `bucket` 和 `endpoint`。附件保留原本的儲存位元組，依原金鑰解開。核對帳本、交易與通行密鑰，用測試帳號開啟照片，再從還原環境試跑備份。

在已設定隔離資料庫 libpq 連線變數的終端執行下列匯入步驟。

```sh
pg_restore --list database.dump | awk '!/^[0-9]+; [0-9]+ [0-9]+ SCHEMA - public( |$)/' > restore.list
pg_restore --dbname "$PGDATABASE" --no-owner --no-privileges --exit-on-error --single-transaction --use-list restore.list database.dump
```

每份快照上傳到 MEGA S4 後都會讀回驗證。清理只計算讀回成功且標記為 `assetpilot-verified` 的快照。保留規則以最近一次成功快照為基準。失敗的候選快照在維護時到期清理。每週回收未被引用的物件並檢查備份庫。
