# Node 與 Go 差異紀錄

| 日期 | 模組 | 差異與原因 | 處理 | 驗證 |
| --- | --- | --- | --- | --- |
| 2026-12-22 | money.Round2 | arm64 可能合併浮點運算，改變捨入結果 | 已修正，乘法後顯式轉成 float64 | TestNumbers |
| 2026-12-22 | TXN-04 備註長度 | 交易編輯 API 接受超出 MCP 上限一個 UTF-16 單位的備註 | 保留 Node 行為，含 emoji 的 200、201、200 單位備註各自保存原文 | core 組 8 次請求，核對新增、PATCH、PUT、讀回及刪除。Go 路由待階段 2 |
| 2026-12-22 | TXN-03 金額輸入 | 文件標示數字，交易路由也會先轉換字串。極長小數在轉換時變為 12.5，入帳 13 元 | 保留 Node 相容行為，零、負數及非數字文字均拒絕。不擴張公開輸入規格 | core 組 9 次請求及兩庫殘留檢查。Go 路由待階段 2 |
| 2026-12-22 | TXN-02 轉帳 | 兩個入口都拒絕跨幣別轉帳。共用帳本路徑漏列 422，另一條路徑允許任意錯誤碼 | 兩處 422 共用 `CrossCurrencyTransfer` 回應規格，保留 Node 行為。台幣轉帳檢查重送、雙向連結和兩種刪除方向 | TestResponseVariants、core 組 16 次請求及兩庫殘留檢查。Go 交易路由待階段 2 |
| 2026-12-22 | TXN-01 外幣刷卡 | 只比對換算函式，無法發現重複計費、連結斷開或刪除時留下手續費 | 增加 15 次請求，分開驗證本金與費用。按 33.40 元計費得 1 元，若誤用 33 元會得到 0 元 | core 組核對新增、改費、歸零、恢復自動計費、連動刪除及測試庫殘留。Go 交易路由待階段 2 |
| 2026-12-22 | TXN-01 台幣換算 | 整數測資遺漏交易路由的小數輸入。缺少匯率時 Go 會中斷，Node 以 1 計算 | 已修正。Go 使用相同預設值並保留零匯率。新增 14 筆，核對小數金額、費用、正負半元與空字串解析錯誤 | TestToTWD |
| 2026-12-22 | STK-01 先進先出 | 原有 2,000 組只有整數股，賣出淨收入、單筆損益和未售批次未納入比對，兩筆差額可能互相抵銷 | 已修正。保留原有計算結果，逐筆比對來源交易、淨收入、損益、剩餘股數與費用，另加 16 組邊界案例 | TestFIFO、TestFIFOSaleDetails |
| 2026-12-22 | 中文名稱與同分分類 | 直接用 x/text/collate v0.45.0 比對時，原有 2,000 筆混合字串順序均不同。新增 12 筆有 3 筆不同，其中前三名由「上班、日用、交通」變為「A、上班、日用」 | 在 PostgreSQL 17 測試庫先做 NFC 正規化，再用 ICU 取得順位，Go 保留同順位的輸入順序。分類原文相同才比較 ID。未更改正式程式 | TestNodeCollation 比對 2,012 組順序及其中 12 組同分建議，check-collate.mjs 檢查 Node 參考資料 |
| 2026-12-22 | 儲蓄目標、熱力圖與儀表板分類 | 原目標與熱力圖都只涵蓋同一段四天，分類資料沒有重複 ID 可供合併 | 保留原有 6,000 筆，新增 14、9、11 筆。核對捨入前的達成狀態、跨年與閏日、零元與空白色階、分類合計及同額排序 | check-reports.mjs 於比對及更新摘要前驗證，Go 移植時逐筆重驗 |
| 2026-12-22 | IMP-02、IMP-03 交易匯入 | 寫入第二筆時斷線，PostgreSQL 已回滾，Node 背景執行緒因未處理連線錯誤而退出，主程式仍等候回覆 | 修正 Node 對客戶端及連線池錯誤事件的處理。失敗時回 500，留下稽核並允許整批重試。檔內與跨次重複的交易都略過，保留壞列的錯誤列號 | core 的 transaction-imports.mjs，兩個測試庫各自核對交易與稽核。Go 接手時重驗 |
| 2026-12-22 | 固定收支與美西時間 | 原本七個時區不含洛杉磯，既有雙站規則在未到期前即停用 | 保留 2,000 筆，另加 10 筆，只有 user-time 的筆數與摘要改變。獨立測試庫核對半年補登、刪除帳戶及美西跨日的實際交易 | check-user-time.mjs、core 組 REC-02～04，Go 接手時重驗 |
| 2026-12-22 | OFX 對帳 | 原案例只有銀行台幣且每檔至多一筆有效交易。無有效列及缺聲明都回 400，僅後者回傳失敗階段 | 保留原案例，增加 11 筆，只有 ofx 的筆數和摘要改變。兩種 400 都驗證完整回應和失敗稽核 | check-ofx.mjs、雙站 investments 組各核對四份對帳、十五筆明細及六筆稽核。Go 匯入待移植 |
| 2026-12-22 | IMP-01 CSV 對帳 | 原有 2,000 筆每檔至多一筆有效交易，缺少整檔解析失敗情境 | 保留原案例，追加 12 筆。解析器保留有效列，對帳 API 遇壞列則拒絕整批。只有 csv 的筆數與摘要改變 | check-csv.mjs、雙站 investments 測試與兩份測試庫逐列查核。Go 匯入待移植 |
| 2026-12-22 | 投資績效標準答案 | 原有 2,000 筆僅涵蓋四天，沒有賣出交易 | 原案例不變，追加 12 筆全年案例，涵蓋平年、閏年、損益、賣出費稅、報價沿用期限及匯率缺漏。只有 performance 的筆數和摘要改變 | compare-golden.mjs 與 check-performance.mjs 驗證 Node，Go 績效待移植 |
| 2026-12-22 | 固定收支 | 只驗筆數會漏掉錯誤日期，單獨測上鎖也無法確認測試能重現重複寫入 | 同一套程式用 20 條連線、讀取後停 20 毫秒。對照組須重現多個請求重複寫入，上鎖後 11 個日期各一筆，重跑新增 0 筆。簡化資料表，完整路由待移植 | TestRecurringGeneratedOnce/unlocked、TestRecurringGeneratedOnce/locked |
| 2026-12-22 | 持股 | 只驗成功次數時，應賣 1,000 股卻只寫 999 股仍可通過 | 對照組須賣到負庫存，上鎖後只賣出一筆且剩餘 0 股。回報筆數、成交筆數與股數均須一致。簡化資料表，完整路由待移植 | TestNoOversell/unlocked、TestNoOversell/locked |
| 2026-12-22 | PostgreSQL 測試就緒 | Linux amd64 在第一次連線驗證 5 秒後逾時。短查詢無法保證 20 條連線都已備妥。健康檢查預設連到不存在的同名庫 | CI 對各指定測試庫實際查詢。測試連線時限為 30 秒，應用程式仍為 5 秒。併發前核對 20 個不同的後端程序與 20 條已歸還連線 | TestPoolDeadlines、TestRecurringGeneratedOnce、TestNoOversell、隔離測試庫延遲 6 秒及錯誤庫名對照 |
| 2026-12-22 | 刪除買進交易 | 一般買進 100 股、隔日全數賣出，單筆與批次刪掉買進都曾回 200，剩 −100 股 | Node 舊 bug（兩邊一起修）。排除整批目標後逐檔累計日終股數。任一天為負則整批拒絕，合法成對刪除保留。Go 已實作資料庫操作，路由待階段 3 接入 | STK-04、TestStockDeletion、TestStockDeletionProtections、TestConcurrentStockDeletion、investments.mjs |
| 2026-12-22 | 帳戶建立、讀取、PUT、PATCH 的 `/updatedAt` | 回應為現行請求或前次寫入的時間 | 兩站共用時鐘，四個案例都核對時間值、欄位與型別 | TestTimestampFormats、雙 Node 逐筆比對 |
| 2026-12-22 | 還款清單的 `/snapshotAt` | 兩次讀取時各取即時快照 | 核對快照時間的值、格式與型別 | getRepaymentCards/success |
| 2026-12-22 | 儀表板 `/dataStatus/generatedAt` | 組裝儀表板當下呼叫 Date.now() | 核對毫秒值、格式與型別 | getDashboard/success |
| 2026-12-22 | 預算、目標與還款計畫 | 兩站各自寫入建立與修改時間 | 預算讀取、目標新增讀取修改、還款計畫讀取修改各指定 `/createdAt` 和 `/updatedAt`。預算更新只指定 `/updatedAt`，新增還款計畫只指定 `/createdAt` | finance.mjs，各時間欄位須存在且格式與型別一致 |
| 2026-12-22 | 固定收支刪除 | Node 刪除不存在的 ID 仍回 200 | 依目前合約保留冪等回應 | deleteRecurring/invalid |
| 2026-12-22 | 交易寫入、讀取與批次更新 | 兩站獨立寫入交易 | createTransaction、getTransactionsTxid、updateTransaction、patchTransactionsTxid、restoreAiNote、batchUpdateTransactions 各指定 `/updatedAt`，交易讀取另指定 `/createdAt` | transactions.mjs，核對金額、標籤、筆數及還原的原文 |
| 2026-12-22 | 照片路徑與時間 | 各站使用獨立的本機資料夾，避免共用照片 | 先比對 `/local/directory` 是否完全等於各站指定目錄，再以變數取代。附件清單只指定 `/attachments/0/createdAt` 為動態時間 | 上傳、列出、讀回二進位檔及刪除 |
| 2026-12-22 | 轉帳與還款 | 兩邊各自決定寫入時間 | 兩個轉帳入口各指定 `/transferOut/updatedAt`、`/transferIn/updatedAt`，還款摘要指定 `/createdAt` | 驗證雙向 ID、還款金額和摘要有效性 |
| 2026-12-22 | `/api/transfers` | 別名使用個人帳戶，不屬於共用帳本資料路由。唯讀者拿不到另一人的個人帳戶 | 依現行行為回 404。共用帳本入口 `/api/transactions/transfer` 則回 403 並寫入拒絕稽核 | createTransfers/viewer、createTransfer/viewer |
| 2026-12-22 | 個人偏好時間 | 最後更新由各站獨立產生，唯讀帳本成員仍可改自己的偏好 | 時區只指定 `/updated_at`，儀表板、常用幣別、預設幣別只指定 `/updatedAt`，同時驗證每個成功回應的型別 | profile.mjs，含唯讀成員情境 |
| 2026-12-22 | 個人定期報表 | 建立和修改均回傳排程時間 | 建立與更新指定 `/createdAt`、`/updatedAt`。驗證排程未啟用、每月最後一天及修改後的小時 | createUserReportSchedules、updateUserReportSchedulesId |
| 2026-12-22 | 手動匯率 | 兩站各自寫入修改時間 | 更新與讀回各指定 `/updatedAt`，核對 USD、匯率、手動註記及時間值與型別。共用帳本停用自動同步 | updateExchangeRatesCurrency、getExchangeRatesCurrency |
| 2026-12-22 | 刪除不存在的投資資料 | 股票交易與定期定額回 200，股利與持股回 404 | 各自依 Node 行為驗證 | investments.mjs 的四個刪除案例 |
| 2026-12-22 | 公開 API 的授權 | 兩名成員的合成權杖有相同寫入範圍。帳本寫入需回 403 且代碼為 Forbidden，不接受範圍不足的錯誤 | 公開 API 使用帳本角色檢查，不經過工作階段的拒絕稽核。分類建議雖用 POST，僅讀取資料，唯讀成員可查詢 | public-api.mjs、coverage.test.mjs |
| 2026-12-22 | 公開 API 的寫入時間 | 各站獨立新增與修改 | 帳戶新增、修改指定 `/account/updatedAt`。交易清單指定 `/transactions/0/updatedAt`，單筆讀取、修改與更新分類指定 `/transaction/updatedAt` | 同時核對金額、分類衝突、原帳戶及清單筆數 |
| 2026-12-22 | 銀行對帳 | 兩站分別建立匯入設定及對帳結果 | 只指定 `/profile/createdAt`、`/profile/updatedAt` 與 `/session/createdAt`。讀回對帳單獨有的差異、金額及對帳 ID | investments.mjs |
| 2026-12-22 | 發票同步 | 獨立 Next.js 測試程序預載本機模擬回應。既有 MCP 用戶端照常解析發票，沒有傳送到外部服務 | 核對兩次同步與連線驗證的呼叫順序，首次匯入 1 張，再次匯入 0 張，並驗證個人支出綁定及解除 | offline.mjs、invoices.mjs |
| 2026-12-22 | 個人 API、MCP 與 Webhook 測試憑證 | 各站獨立簽發，一次性值不會相同 | 先檢查類型、32 位元組的 Base64URL 編碼、公開前綴與本文一致，並要求兩站值不同。只替換已驗證的一次性值，前綴用 save 供後續核對。無對外投遞 | TestIssuedCredentials、credentials.mjs |
| 2026-12-22 | 個人憑證時間 | 各站按請求時間建立 | 發行及撤銷 API 權杖指定 `/token/createdAt`、`/token/expiresAt`。新增及修改 MCP 憑證指定 `/credential/createdAt`。兩種 Webhook 新增與修改指定 `/subscription/createdAt`、`/subscription/updatedAt` | 核對擁有者可變更自己的測試帳戶，唯讀者無法變更他人帳戶的憑證 |
| 2026-12-22 | 後台個人報表排程 | 各站獨立產生時間 | 新增與更新指定 `/createdAt`、`/updatedAt`。篩選後的清單指定 `/0/createdAt`、`/0/updatedAt`。核對相同 ID、更新小時與停用狀態 | admin.mjs |
| 2026-12-22 | 管理員重設本機密碼 | 未登入在進入路由前即回 401。已登入的管理員與唯讀者均收到已停用的 410 | 依 HTTP 實測保留差異，確認錯誤代碼為 password_auth_disabled | updateAdminUsersIdPassword |
| 2026-12-22 | 後台稽核清理 | 清理截止日依每站請求時間計算 | 只指定 `/cutoff` 並檢查時間格式，合成庫各刪除 1 筆過期資料，保留 180 日 | createAdminDataAuditPurge |
| 2026-12-22 | 舊版報表手動執行 | 既有端點固定回 501，現行個別排程停用時回 disabled | 僅為此舊端點追加 501 狀態，另核對寄送筆數為零 | createAdminReportScheduleRunNow、createAdminReportSchedulesIdRunNow |
| 2026-12-22 | 校時與稽核匯出 | 回應含實際時間、程序運行秒數及精確到秒的檔名 | 只在 admin 子程序固定兩站的 Date 及 uptime，使用記憶體內 DNS 與 NTP 回應，逐欄比對 500 毫秒偏移與校正後的 2,000 毫秒偏移，以及完整的下載標頭 | clock.mjs、admin.mjs |
| 2026-12-22 | 管理員憑證與金鑰排程 | 不得使用主機的實際憑證或啟動金鑰輪替 | 指定各自暫存 SSL_PATH，以 Node 內建公開憑證驗證指紋與移除功能，不含私鑰。測試庫只寫入停用排程與暫停狀態 | admin.mjs、twins.mjs |
| 2026-12-22 | 投資行情與匯率 | 價格和股利來自同一組合成回應，兩站獨立記錄抓取時間 | 批次查價只指定 `/results/0/fetchedAt`，匯率更新只指定 `/updatedAt`。驗證個股與基準價格、股利匯入筆數及實際使用的資料來源 | market.mjs、investments.mjs |
| 2026-12-22 | OAuth 授權與 MCP | 兩站固定同一秒簽發不同的測試用戶端密鑰、授權碼與存取權杖。驗證長度及編碼，逐一檢查回傳網址、state 與簽發來源，不連線至回傳網址 | 兩位成員分別以 PKCE 換取唯讀權杖、初始化 MCP、比對完整事件與協定版本，再查兩個測試庫各有兩筆撤銷紀錄。已驗證身分的 MCP GET、DELETE 依既有無狀態模式要求 405 | oauth.mjs、TestLocalOAuthGrant、twins.mjs |
| 2026-12-22 | 登入狀態、App 交接及 Passkey 挑戰 | 分別檢查隨機值的長度與編碼、挑戰 UUID、Apple 與 Google 綁定值與 HttpOnly Cookie 一致。登入時間固定，兩位成員各自兌換裝置綁定的憑證 | Apple state 與 App integrity nonce 在無 Cookie 時由代理層回 401。Google state 與登入挑戰為公開端點。依實際 HTTP 驗證 | identity.mjs、TestIdentityReceipts |
| 2026-12-22 | 登出及帳號自助移除 | 兩個刪除路徑各使用不同的拋棄式帳號。唯讀者無法用別人的電子信箱確認刪除，也不能修改別人的 Passkey | 查兩站登入工作階段撤銷者、剩餘使用者及擁有者最後一組 Passkey | identity.mjs、twins.mjs |
| 2026-12-22 | Web Push | 使用合成裝置，分別以唯讀者、擁有者登入同一裝置。確認裝置 ID 不變，前一位使用者試送回 409 | 在隔離程序以記憶體接收 HTTPS 請求，檢查加密格式、VAPID 標頭及內容長度，每站僅接收 1 次。再核對依 ID 及端點解除訂閱各刪除 1 筆 | push.mjs、offline.mjs、twins.mjs |
| 2026-12-22 | 儲存設定、版本檔與加密上傳 | 僅使用暫存設定。S3 的 DNS、版本檔與加密物件上傳由本機記憶體處理，檢查簽署標頭、檔案長度及 APB1 格式。兩站各產生不同的備份檔名，核對物件路徑與檔名一致 | Restic 排程停用，僅驗證排入及讀回工作。還原後驗證工作維持 queued，未啟動備份程序 | storage.mjs、twins.mjs |
| 2026-12-22 | 帳本 ZIP 與 PostgreSQL 備份還原 | 固定兩站匯出時間並比較整份 ZIP，將每站自己的檔案送回本站，兩個帳戶均略過。APB 使用不同的隨機鹽，檢查版本、大小、傳輸格式、檔名時間及 UUID，逐站實際還原 | 核對還原前暫存副本有兩份、還原成功紀錄存在、備份後才寫入的下載紀錄消失。每站的還原前路徑以獨立變數保留 | archive.go、TestArchiveRelay、storage.mjs |
| 2026-12-22 | App 通知與收據辨識 | 兩位測試成員分別取得綁定裝置與工作階段的通知權杖，舊版同意書回 409。唯讀者使用自己的權杖可解析通知，對共用帳本送收據則回 403 並寫稽核 | 本機模擬 DNS、HTTPS 通知模型與 HTTP 圖片辨識，每站核對三次通知及一張圖片，核對草稿金額、店名與幣別 | recognition.mjs、twins.mjs |
| 2026-12-22 | 復原碼與復原工作階段 | 兩位成員各取得 10 組格式正確且互不重複的復原碼，分別使用自己的信箱與第一組復原碼。僅在比對器記憶體留存需要的值 | 檢查復原 Cookie 的路徑、HttpOnly、SameSite 及 600 秒期限，各自取得挑戰並註冊新 Passkey。核對每人用掉 1 組復原碼、其餘 9 組已撤銷，舊登入全部撤銷，只有新工作階段有效 | recovery.mjs、TestRecoveryReceipts、twins.mjs |
| 2026-12-22 | Passkey 註冊與登入 | 每站每位成員使用獨立的臨時軟體驗證器，先向本站取得新挑戰，再註冊及簽章登入。比對註冊與登入回傳的帳號和登入方法，並要求登入使用註冊回傳的憑證 ID | 核對兩位成員的簽章計數均為 1。四次前置挑戰不計入覆蓋數。未測實體裝置 | passkeys.mjs、TestLocalPasskeyCeremonies、twins.mjs |
| 2026-12-22 | 首次設定 | 空白資料庫以當次測試專用的一次性憑證建立首位使用者，核對挑戰所含的 ID 與登入者相同、初始化已關閉且憑證已消耗 | 有帳本唯讀者的資料庫已完成初始化，另起一對測試站核對兩個寫入都回 404，原管理員保留且未新增 Passkey | setup.mjs、runsFor、twins.mjs |
| 2026-12-22 | Google 與 Apple 登入及綁定 | 每位成員先綁定再登入。Google 交換授權碼、讀取個人資料，Apple 以本機測試簽章搭配當次挑戰與暫時公鑰。兩者的真人驗證均由本機模擬 | 逐一核對兩名成員的授權狀態、綁定 Cookie、身分識別與四筆登入稽核。Apple 公鑰容許兩條路由共用快取 | providers.go、providers.mjs、twins.mjs |
| 2026-12-22 | 兩個 Node 測試站的資料庫時間 | 逐欄比對會把先後收到請求的時間差誤判成漏寫 | 只在測試子程序使用同一個 Date，後台保留既有 NTP 測試。資料庫中的時間仍需完全相同 | local.mjs |
| 2026-12-22 | 資料庫主鍵與關聯 | 稽核等內部資料的 UUID 不會出現在 HTTP 回應 | 只記錄各測試站實際簽發的 UUID，以產生順序配對，保留有無連字號的格式。同步替換關聯與 JSON 中相同的識別碼後，依宣告的主鍵順序重新排序。未簽發的值逐字比較 | database.test.mjs、local.mjs |
| 2026-12-22 | 邀請與安全憑證 | 每站各自簽發，資料庫只保存摘要或密文 | 從本機信件、API、MCP、OAuth、通知授權、復原流程和登入 Cookie 各自核對儲存的摘要。API 與 Webhook 同查前綴，Webhook 用臨時測試金鑰實際解密。Passkey 對應本次軟體驗證器的識別碼及公鑰。已驗證的欄位以該次簽發的順序與種類配對，保留擁有者、期限及撤銷狀態 | TestReceipts、database.test.mjs、local.mjs |
| 2026-12-22 | OpenAPI 狀態碼 | 兩個 Node 站回傳相同結果時，單純比對無法找出文件落差。每站有 297 筆狀態碼不符 | 已修正 145 個操作的 286 組狀態碼，含六個建立操作的 201 及其回傳欄位。未使用概括所有回應的 default | local.mjs、check:openapi |
| 2026-12-22 | OpenAPI 內容 | 舊版 nullable 寫法使部分結構無法編譯，另有推播偏好、匯率、未分類交易、附件及撤銷授權的描述不符 | 已依程式及測試結果修正規格，保留 Next.js 行為。在動態欄位比對前驗證每站原始回應。只列說明的狀態碼沒有欄位約束 | TestRepositoryContract、TestIdenticalResponsesMustBothMatchContract、雙站共 2,590 筆 |
| 2026-12-22 | 成功回應的本文 | 105 個 200 或 201 回應僅有說明，兩站回傳相同錯誤仍可能通過 | 已依路由與合成回應補上 103 個 JSON 及 1 個 HTML 的結構。OAuth 撤銷維持空本文，若回應多出任何位元組就失敗。邀請與復原碼狀態不得夾帶其他欄位 | TestResponseSchemas、TestResponseVariants、TestEmptyResponse |
| 2026-12-22 | 固定時間的回應 | 兩站已有相同時鐘，沿用早期的時間例外會漏掉 1 毫秒的差異 | 62 個情境共 86 處保留格式檢查，全部逐欄比值，移除 `ignore` | TestFixedClockTimestamps、coverage.test.mjs |
| 2026-12-22 | 回應標頭與 Cookie | 只取第一筆標頭、略過到期日及將整段屬性轉小寫會漏掉差異 | 七種一般標頭核對全部值。Cookie 檢查名稱、有無值、到期時間、路徑大小寫與其他屬性，保留屬性順序的彈性 | TestRepeatedResponseHeaders、TestResponseCookies、TestMalformedCookies |
| 2026-12-22 | JSON 數值 | 浮點解碼會把 9007199254740992 和 9007199254740993 當成相同值，也會在遮蔽憑證後改變無關數字 | 比對器保留數字原文，只有寫法不同時才用既有的 apd 比較十進位值 | TestExactResponseNumbers、TestMaskingKeepsExactNumbers、TestExactNumericExpectation |
| 2026-12-22 | OpenAPI 錯誤回應 | 59 個操作有 148 個狀態只列說明，另有共用錯誤結構會接受空物件 | 依路由和合成資料補齊結構。一般錯誤要求 error，通知辨識改按狀態驗證 code。區分全站與權杖或通知服務的限流回應 | TestResponseSchemas、TestResponseVariants |
| 2026-12-22 | 台股代號 | 舊文件將查無代號列為 404 | 查無代號應為 200 且 found 為 false。無效格式回 400，股價查詢失敗可回 500 | getTwseStock/not-found、TestResponseVariants |
| 2026-12-22 | 發票請求大小 | 一般登入與 API Token 共用 64 KiB 限制，大小及欄位錯誤會在不同階段被拒絕 | 使用互斥的綁定與分攤欄位，在上限應收到 400 ValidationError，多一個位元組應收到 413 PayloadTooLarge | patchInvoice、patchV1Invoice 的 at-limit 與 too-large |
| 2026-12-22 | INV-01 部分金額及多筆候選 | 同日有 100 元及 20 元兩筆支出，總額 120 元的發票一次只接受一筆交易 | 核對兩種登入的候選順序、綁定 100 元、拒絕陣列且保留原綁定、改綁 20 元和解除 | invoices.mjs、coverage.test.mjs |
| 2026-12-22 | INV-02 異動及刪除 | 改額後等候重新確認，改為收入或刪除交易會解除綁定。刪除後資料庫保留最後確認的金額 | 透過兩站更新支出、讀回分攤與解除原因，另查兩庫的外鍵、金額、自動配對旗標和剩餘交易 | withInvoiceBindings、verifyInvoiceBindings |
| 2026-12-22 | 發票與還款分攤 | 奇數付款平分時，發票的等餘數依品項順序補足，還款的負殘差由並列最大欠款的第一張吸收 | 新增 12 筆發票與 15 筆還款。一般比對和更新摘要前都驗證輸入、順序、金額和錯誤 | check-allocations.mjs、shared/repayment-allocation/cases.json |
| 2026-12-22 | STK-02 股票手續費及交易稅 | 預設 ETF、權證稅率相同，僅用預設值無法區分兩個欄位。先轉浮點數也可能使金額跨越取整門檻 | 新增 20 筆合成設定，逐筆驗證當沖日期、不同稅率、最低金額與原始字串精度 | check-fees-tax.mjs、extended.mjs |
