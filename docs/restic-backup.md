# Restic 定期備份與還原

AssetPilot 在原本的容器內執行 Restic。超級管理員可在「設定 → 資料匯出／匯入」查看執行結果、調整備份條件和手動啟動。預設時段是臺北時間 00:00、06:00、12:00、18:00。保留最近 14 天的所有成功快照，並至少保留最新 8 份。

## 首次設定

1. 在 MEGA S4 建立專用私有桶與受它限制的金鑰，確認可列出、讀取、寫入、刪除 Restic 物件。保留政策由 Restic 管理。整桶或前綴的到期清除規則會破壞快照共用的物件。
2. 將 `.env.example` 的 `ASSETPILOT_RESTIC_*` 變數放入 Coolify 的執行期設定。備份庫的密語、端點、簽名區域和存取金鑰另存到密碼管理器。Supabase 的 `DIRECT_URL` 使用 Session pooler 或直連，並沿用正式環境的 TLS 驗證設定。資料庫備份涵蓋 AssetPilot 使用的 `public` schema。Docker 映像提供 PostgreSQL 17 與 19 的匯出工具，連到 PostgreSQL 18 以上時使用 `pg_dump-19`。不使用 Docker 映像時，請在 `PATH` 提供與資料庫相符的 `pg_dump`，或以 `ASSETPILOT_PG_DUMP_19` 指定 PostgreSQL 19 匯出工具路徑。資料目錄預設為 `/app/data`，可用 `ASSETPILOT_RESTIC_DATA_DIR` 指定掛載位置。`ENV_PATH` 是應用環境檔的位置。
3. 在可信的維運終端，以相同的 S4 憑證設定 `AWS_ACCESS_KEY_ID`、`AWS_SECRET_ACCESS_KEY`、`AWS_DEFAULT_REGION` 和 `RESTIC_PASSWORD`。令 `RESTIC_REPOSITORY` 指向 `s3:https://<端點>/<私有桶>/assetpilot`，執行 `restic -o s3.bucket-lookup=path init`。既有備份庫以 `snapshots` 確認，沿用原密語。
4. 按「立即備份」，讀回成功的快照並完成一次隔離還原，再啟用自動備份。歷來確認找不到原檔或金鑰的附件，可用 `ASSETPILOT_RESTIC_KNOWN_GAPS` 記下附件 ID 與 `missing_file` 或 `decrypt_failed`。只涵蓋逐筆查明的舊缺件，備份清單會保留缺件紀錄。新的缺件或讀取錯誤會讓該次備份失敗，上一份成功快照仍可用。

## 替備份裡的密鑰上鎖

快照同時有資料庫和網站的設定，設定裡有解開資料的密鑰。設定備份公鑰以後，網站的設定與整個資料目錄會另外上鎖成 `secrets.tar.age`，只有離線保存的私鑰打得開，伺服器自己也打不開。沒有設定時，知道備份庫密語的人就看得到所有密鑰。

1. 在自己的電腦安裝 [age](https://github.com/FiloSottile/age) 1.4 以上，執行 `age-keygen -o assetpilot-backup.key`。檔案裡 `AGE-SECRET-KEY-PQ-1` 開頭的那一行是私鑰，`age1pq1` 開頭的是公鑰。只接受這種能抵抗量子電腦的公鑰。
2. 私鑰至少保存兩份，例如密碼管理器和放在另一個地點的紙本。**不要放在伺服器上，也不要放進任何備份。弄丟私鑰，就拿不回備份裡的密鑰。**
3. 把公鑰設定為 `ASSETPILOT_BACKUP_RECIPIENT`，重新啟動後按「立即備份」。公鑰填錯時備份會失敗，不會改存成沒上鎖的。
4. 用下面的「隔離還原」實際還原這一份，確認裡面有 `secrets.tar.age`，而且私鑰打得開，再把它當成正式的備份。管理後台顯示的是之後的備份會不會上鎖，不代表以前的快照。

上鎖的內容每次都不同，Restic 不能重複利用，所以每份快照都會整份重傳。資料目錄放了很大的其他檔案時，備份庫會明顯變大。

沒有上鎖的只有資料庫匯出檔、照片，以及資料目錄裡還原和搬遷前留下的資料庫副本。設定以前的快照不會改變，裡面的密鑰仍然只靠備份庫密語保護，要等它們過期。

自己寫的備份工作可以用 `assetpilot backup:seal --input=<資料夾> --output=<檔案.age>` 上鎖，不需要資料庫。資料夾是空的，或裡面有捷徑指到外面、指到不存在的檔案時會失敗。用絕對路徑的捷徑在還原到別處後要重建，檔案內容不受影響。

## 隔離還原

1. 用備份庫憑證執行 `restic snapshots --host assetpilot --tag assetpilot-verified`，選擇完整快照 ID。執行 `restic restore <ID> --target <新建的私人目錄> --verify`。在還原目錄下找出 `manifest.json` 與同層資料檔。
2. 用 `manifest.json` 核對 `database.dump` 和附件原檔的 SHA-256。用 PostgreSQL 19 的 `pg_restore --list database.dump`（AssetPilot 映像內為 `pg_restore-19 --list`）查看備份標頭。`Dumped from database version` 是來源伺服器版本，`Dumped by pg_dump version` 是匯出工具版本。用與匯出工具相同主版本的 `pg_restore`，並選用同版或更新版的空隔離資料庫。原本用 17 匯出的舊備份也適用此方式。AssetPilot 映像內，17 用 `pg_restore`，19 用 `pg_restore-19`。標準 PostgreSQL 已含 `public` schema，產生還原清單時略過 `SCHEMA - public` 這一筆。Supabase 作為還原目標時，匯入前先停用 Data API，依部署設定重設應用角色權限。驗證資料表的公開存取權限後再開放流量。
3. 有 `secrets.tar.age` 時，先在 `manifest.json` 所在的資料夾解開，它會補上 `data/` 的檔案，並換成完整的 `deployment.json`：

   ```sh
   age --decrypt -i <私鑰檔> -o secrets.tar secrets.tar.age
   tar -xf secrets.tar
   ```

   解開後的檔案都是明文，用完連同 `secrets.tar` 一起刪除。接著將 `data/` 還原到應用磁碟區，從 `deployment.json` 取回原應用設定和解密金鑰，包含 `ASSETPILOT_BACKUP_RECIPIENT`，否則之後的備份不會上鎖。另設定隔離資料庫與照片桶。使用 OpenBao 的部署，請從密碼管理器提供 `OPENBAO_TOKEN`，以原本的 Transit 金鑰解開資料庫保存的根金鑰密文。若清單包含 `external-ssl/`，按記錄的 `sslRoot` 還原該目錄。`externalTlsFiles` 記錄另外掛載的 TLS 憑證與金鑰，依 `originalPath` 還原，或將部署設定改為隔離環境的新位置。
4. 依清單把本機附件放回照片根目錄下的 `localPath`，把 S3 附件以原 `objectKey` 上傳到隔離照片桶並核對雜湊。若照片桶或端點變更，依清單中的附件 ID、原桶與物件鍵，在目標資料庫更新 `transaction_attachments` 的 `bucket` 和 `endpoint`。附件保留原本的儲存位元組，依原金鑰解開。核對帳本、交易與通行密鑰，用測試帳號開啟照片，再從還原環境試跑備份。

在已設定隔離資料庫 libpq 連線變數的終端執行下列匯入步驟。

```sh
PG_RESTORE=pg_restore # 在 AssetPilot 映像還原由 PostgreSQL 18 以上匯出的備份時改用 pg_restore-19
"$PG_RESTORE" --list database.dump > backup.toc &&
  awk '!/^[0-9]+; [0-9]+ [0-9]+ SCHEMA - public( |$)/' backup.toc > restore.list &&
  "$PG_RESTORE" --dbname "$PGDATABASE" --no-owner --no-privileges --exit-on-error --single-transaction --use-list restore.list database.dump
```

每份快照上傳到 MEGA S4 後都會讀回驗證。遇到儲存庫鎖時，Restic 最多重試 35 分鐘，之後只清理過期鎖再嘗試一次。清理依 `assetpilot-verified` 快照及資料庫內成功紀錄計算，並以最近一次成功快照為基準。還原較舊的資料庫後，儲存庫內缺少成功紀錄的快照會保留供查核。每週到期的空間回收和備份庫檢查可隨下一次備份執行，該次備份失敗時仍會檢查備份庫，並保留現有的成功快照。
