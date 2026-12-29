// 由 tools/generate-app-content.mjs 產生，不要手改。
// 正本是 lib/i18n/publicLegalContent.ts 與 lib/external-apis.json。

/// 一段內容。[type] 是 `p`、`h3`、`ul`、`note` 或 `warning`，`ul` 的每一項在 [items]。
typedef LegalBlock = ({String type, String text, List<String> items});
typedef LegalSection = ({String title, List<LegalBlock> blocks});
typedef LegalText = ({
  String title,
  String subtitle,
  String contents,
  String updated,
  List<LegalSection> sections,
  List<({String href, String label})> links,
});

/// 會連到的外部服務。[attribution] 是規定要標示的來源。
typedef OutsideService = ({
  String name,
  String description,
  String url,
  String? attribution,
  String category,
});

const LegalText legalPrivacy = (
  title: '隱私權政策',
  subtitle: '本政策說明我們如何收集、使用及保護您的個人資料，請詳細閱讀。',
  contents: '目錄',
  updated: '最後更新日期：2026 年 12 月 27 日',
  sections: [
    (title: '適用範圍', blocks: [
      (type: 'p', text: '本隱私權政策由 AssetPilot 發布，適用於 AssetPilot 應用程式與網頁服務的所有使用者。當您存取或使用本服務時，即表示您同意本政策所描述的資料處理方式。', items: []),
      (type: 'p', text: '官方服務由 AssetPilot 營運。使用獨立部署的服務時，請向該部署的管理者確認其資料處理方式。', items: []),
      (type: 'p', text: '本服務並非針對 13 歲以下兒童設計，我們不會在知情的情況下收集兒童的個人資料。', items: []),
    ]),
    (title: '收集的資料', blocks: [
      (type: 'h3', text: '帳號資料', items: []),
      (type: 'ul', text: '', items: [
        '電子信箱與顯示名稱。',
        '使用 Google 登入、註冊或綁定時，會儲存對應的帳號識別碼及用於帳號的電子信箱，顯示名稱依提供者及帳號設定取得。',
        '使用 Apple 登入、註冊或綁定時，會儲存 Apple 提供的帳號識別碼及帳號使用的電子信箱。選擇「隱藏我的電子郵件」時，Apple 可能提供轉寄地址。伺服器會加密保存可供日後撤銷的 Apple 授權權杖。',
        'LINE 整合停用前已儲存的舊 LINE 使用者識別碼。',
        'Passkey 公開金鑰資料（僅啟用 Passkey 時）。',
      ]),
      (type: 'h3', text: '財務資料', items: []),
      (type: 'ul', text: '', items: [
        '交易記錄、帳戶資訊、預算設定、固定收支設定。',
        '股票買賣紀錄、股利紀錄、分類與標籤資料。',
      ]),
      (type: 'h3', text: '交易附件（選配）', items: []),
      (type: 'p', text: '您可自行選擇附加收據相片或檔案；若未使用此功能，本服務不會存取您的相片或檔案。', items: []),
      (type: 'h3', text: '系統日誌', items: []),
      (type: 'ul', text: '', items: [
        '為維護帳號安全、排查登入問題與進行安全稽核，我們會記錄登入成功及失敗的嘗試，包括時間、登入方式、結果與失敗原因、來源 IP、國家或地區、瀏覽器或 App 提供的用戶端資訊及裝置識別碼。可取得時也會記錄帳號識別碼、電子信箱及是否屬於管理員帳號。',
        '伺服器請求與錯誤日誌，用於診斷與維護。',
        '行動版可能送出當機、效能、裝置診斷、Android ANR 與 iOS App Hang 資料，工作階段畫面紀錄會套用敏感內容遮罩；不附帶截圖或畫面階層，也不啟用 Sentry 使用者回饋表單。建置時上傳的除錯符號只用於還原當機堆疊，不含使用者內容。部署者啟用 Sentry 時，Web 與伺服器端可能送出錯誤與效能診斷資料；不收集帳號身分、Cookie、請求標頭或內文、網址查詢參數，也不錄製 Web 畫面回溯。',
      ]),
      (type: 'note', text: '本服務不收集廣告識別碼、行為追蹤資料或任何與財務管理無關的個人資料。', items: []),
    ]),
    (title: '資料使用目的', blocks: [
      (type: 'ul', text: '', items: [
        '提供服務：顯示財務資料、計算報表與統計分析。',
        '帳號驗證：確認身份以保護帳號安全。',
        '功能運作：固定收支、股價同步、匯率更新等自動化功能。',
        '安全防護：偵測異常登入行為。',
        '資料匯出：依您選擇產生支援的 CSV、Excel 或個人資料包，這些檔案沒有加密，請妥善保管。具備權限的管理員可另匯出加密整庫備份。',
      ]),
      (type: 'p', text: '我們不會將您的資料用於廣告投放、行銷分析或任何與服務無關的商業目的。', items: []),
    ]),
    (title: '資料儲存與安全', blocks: [
      (type: 'h3', text: '加密儲存', items: []),
      (type: 'p', text: '一般財務紀錄存放在 PostgreSQL。加密整庫備份（.apb）、加密搬遷檔（.apm）及部分應用程式機密採加密保護。部署者可啟用照片加密，保護啟用後上傳的交易照片。主機的磁碟及資料庫所在儲存空間由各部署者管理。', items: []),
      (type: 'h3', text: '登入安全', items: []),
      (type: 'p', text: '登入時會依你選用的方式驗證身分。可用選項包括 Passkey、Google，以及網頁與 iOS App 上的 Apple 登入。', items: []),
      (type: 'h3', text: '傳輸安全', items: []),
      (type: 'p', text: '官方網站透過 HTTPS 傳輸。Web 登入使用 authToken Cookie 保存 JWT，正式模式會設定 HttpOnly 與 Secure。', items: []),
      (type: 'h3', text: '安全防護措施', items: []),
      (type: 'ul', text: '', items: [
        'HTTP 安全標頭、登入速率限制、CORS 來源控制。',
        '內容安全政策限制可載入的前端資源與連線來源。',
        '輸入資料的 XSS 防護處理。',
      ]),
    ]),
    (title: '資料分享', blocks: [
      (type: 'p', text: '本服務不會將您的個人資料或財務資料出售、出租或分享給第三方，除非有您的明確同意、法律要求，或為完成您啟用的功能而必要。', items: []),
      (type: 'ul', text: '', items: [
        '依市場向臺灣證券交易所、櫃買中心或 Yahoo Finance 查詢股票代號與相關公開市場資料。',
        '匯率同步時會向 exchangerate-api.com 查詢匯率。',
        '您連上發票存摺後，本站會加密保存您提供的唯讀金鑰，並用它向發票存摺（Invos）取得您的發票。解除連線時刪除金鑰，已經取得的發票會留在帳本。',
        '獲您授權的 MCP 或 API Token 客戶端可依憑證權限讀取財務資料，包括憑證有權存取的共享帳本。',
        '啟用 Webhook 時，訂閱的交易事件會送往您設定的端點。事件資料可能包括金額、日期、帳戶與分類識別碼及備註。',
        '啟用瀏覽器推播後，本站會保存裝置的訂閱資訊，並透過訂閱所指定的推播服務傳送加密提醒。',
        '在手機 App 打開通知後，本站會保存這支手機的推播識別碼，並透過 Google（Firebase Cloud Messaging）或 Apple（APNs）傳送提醒。通知只說明是帳單、預算或股利，不含金額、帳戶、分類或股票名稱。登出、關閉通知或 90 天沒有打開 App 後，就不再使用並刪除識別碼。',
        '登入稽核可能將 IP 傳送至 IPinfo 查詢國家或地區。使用 Apple 登入時，服務會與 Apple 交換授權資訊以驗證身分及撤銷授權。',
        '帳本邀請、已設定的排程報表及測試信會透過 SMTP 或 Resend 寄送。寄信通道會收到收件地址及信件內容，報表可能包含財務摘要與已選的明細。',
        '管理員使用上傳功能時，會將已加密的 .apb 整庫備份送至設定的 MEGA S4 儲存空間。',
        '行動版可能將當機、效能、裝置診斷資料，以及發生錯誤時的遮罩後畫面回溯傳送至 Sentry；不傳送截圖、畫面階層或 Sentry 使用者回饋。部署者啟用 Sentry 時，Web 與伺服器端錯誤及效能診斷資料也會傳送至 Sentry（不含帳號身分、Cookie、請求標頭或內文、網址查詢參數與 Web 畫面回溯）。您選擇使用收據辨識時，伺服器會將所選收據影像傳給部署者設定的辨識服務。',
        '啟用 iPhone 手機通知自動記帳時，AssetPilot 會將已篩選與遮蔽識別資料的消費通知來源、標題、副標題、本文、時間和帳號設定的時區，送到您在啟用時同意的第三方辨識服務，例如 Google Gemini。服務提供者依其資料政策處理資料。',
      ]),
      (type: 'p', text: 'AssetPilot 的辨識端點以記憶體處理通知。待辨識的遮蔽文字加密存於同一支 iPhone，辨識完成、關閉功能或逾期後處理時清除。待辨識期限為七天。草稿可在交易頁刪除，通知分享可在 App 設定隨時關閉。', items: []),
    ]),
    (title: 'Cookie 與本地儲存', blocks: [
      (type: 'p', text: 'Web 使用 authToken Cookie 登入。舊版客戶端呼叫語系相容 API 時可能收到 locale Cookie，值固定為 zh-TW。', items: []),
      (type: 'p', text: '瀏覽器 localStorage 會儲存部分畫面偏好；使用離線記帳時，也會暫存待同步的交易或轉帳內容，網路恢復後由應用程式送至 AssetPilot 伺服器。', items: []),
      (type: 'p', text: '手機 App 會在手機裡保存下列資料：', items: []),
      (type: 'ul', text: '', items: [
        '登入憑證與上次看到的首頁內容，存在系統的加密儲存空間（iOS 鑰匙圈或 Android Keystore 加密的儲存空間），登出時刪除。',
        '離線草稿與沒存完的「記一筆」，同樣存在加密儲存空間。草稿送出後刪除，沒存完的「記一筆」最多保留 7 天。登出後兩者都會保留，同一個帳號再登入時可以繼續。',
        '離線草稿的照片，存在 App 專用的資料夾。iPhone 會先加密再保存；Android 沒有另外加密，由系統隔離，其他 App 讀不到。',
        '桌面小工具要顯示的內容，登出時刪除。iPhone 只有本月收支，金額預設遮住；Android 另有帳戶與持股總額、最近幾筆交易和近期提醒。',
        '匯入、匯出與備份用到的檔案只會暫放，用完就刪除。您存到其他地方的檔案由您自行保管。',
        '外觀、排序等顯示偏好，以及目前選擇的帳本。',
        '常用的分類與帳戶各用了幾次、對帳處理到哪裡，以及還不知道結果的匯入、還原或上傳（檔名、筆數或送出時間）。這些不含金額與備註，登出後仍留在手機。',
      ]),
    ]),
    (title: '第三方服務整合', blocks: [
      (type: 'ul', text: '', items: [
        'Google Identity Services 與「使用 Apple 登入」用於選用的登入或帳號綁定。Passkey 由本站配合裝置或憑證管理器驗證。',
        '臺灣證券交易所、櫃買中心、Yahoo Finance、exchangerate-api.com 與 IPinfo 用於市場資料、匯率與登入位置查詢。',
        '發票存摺（Invos）用於取得您連線後的電子發票。',
        'SMTP 與 Resend 用於帳本邀請、報表及測試信。',
        'Google Firebase Cloud Messaging 與 Apple Push Notification service 用於傳送手機 App 的通知。',
        'MEGA S4 用於管理員上傳已加密的整庫備份。',
        'Google Play Integrity API 用於 Android App 完整性驗證。',
        'Sentry 用於行動版當機與診斷監控；部署者啟用時，也用於 Web 與伺服器端錯誤及效能診斷。',
        'Cloudflare Turnstile 在啟用時協助檢查登入或復原流量。網站由自身提供字型、圖示及圖表資源。',
      ]),
    ]),
    (title: '您的權利', blocks: [
      (type: 'ul', text: '', items: [
        '查閱權：可在帳號設定中查閱帳號資料與登入紀錄。',
        '資料可攜權：可匯出財務資料。',
        '更正權：可直接編輯交易記錄或帳號資訊。',
        '刪除權：可在帳號設定中刪除帳號。使用官方服務時，可前往「刪除帳號與資料」（https://asset.shao.one/account-deletion）查看步驟。無法登入時，可寄信至 assetpilot@shao.one 提出刪除請求。獨立部署的資料請求由該站處理。',
      ]),
      (type: 'p', text: '刪除帳號、解除 Apple 綁定或復原帳號時，系統會將加密保存的 Apple 授權權杖排入撤銷。暫時未能撤銷時會重試，待撤銷權杖最多保留 30 天。若舊帳號缺少撤銷所需的權杖，仍可刪除 AssetPilot 帳號，並可在 Apple 帳號設定停止對 AssetPilot 使用「使用 Apple 登入」。', items: []),
      (type: 'warning', text: '刪除帳號會移除帳號與個人資料。請先匯出所需資料，並移交或刪除您擁有的共享帳本。保留的共享帳本資料與活動紀錄仍依帳本權限提供給其他成員。系統會嘗試清除個人附件的實體檔案，儲存服務中斷時可能無法清除。', items: []),
    ]),
    (title: '資料保留期限', blocks: [
      (type: 'p', text: '帳號頁面最多顯示最近 100 筆登入紀錄，超過 90 天的資料會在例行清理時移除。另為安全維護保留的登入嘗試紀錄，目前沒有固定的自動清理期限。刪除帳號時，會清除與該帳號相連的成功登入嘗試，並從保留的失敗嘗試中移除帳號識別碼、替換電子信箱。來源 IP 和用戶端資訊等欄位可能保留。既有備份依各服務的備份管理方式處理。', items: []),
    ]),
    (title: '政策更新', blocks: [
      (type: 'p', text: '我們可能因應法規調整或功能更新而修訂本隱私權政策。重大變更時，將透過版本更新資訊通知使用者。', items: []),
      (type: 'p', text: '繼續使用本服務即視為接受最新版本的隱私權政策。', items: []),
    ]),
    (title: '聯絡我們', blocks: [
      (type: 'p', text: '若您對本隱私權政策有任何疑問，或需要行使資料權利，請透過 assetpilot@shao.one、帳號設定頁面中的意見回饋功能，或您的系統管理員聯絡我們。', items: []),
    ]),
  ],
  links: [
    (href: '/account-deletion', label: '刪除帳號與資料'),
    (href: '/terms', label: '服務條款'),
    (href: '/api-credits', label: 'API 使用與授權'),
    (href: '/', label: '返回首頁'),
  ],
);

const LegalText legalTerms = (
  title: '服務條款',
  subtitle: '使用本服務前，請詳細閱讀以下條款。繼續使用即表示您同意本條款之內容。',
  contents: '目錄',
  updated: '最後更新日期：2026 年 12 月 27 日',
  sections: [
    (title: '服務說明', blocks: [
      (type: 'p', text: '「AssetPilot」是一款個人財務管理應用程式，提供記帳、預算管理、股票紀錄、報表分析等功能，並以網頁、Android 與 iOS 行動應用程式形式提供。', items: []),
      (type: 'p', text: '官方服務由 AssetPilot 營運，預設後端為 asset.shao.one。使用獨立部署的服務時，由該部署的管理者負責維運。', items: []),
      (type: 'note', text: '本服務僅供個人財務記錄與管理用途，不提供任何投資建議、財務諮詢或金融服務。', items: []),
    ]),
    (title: '帳號與存取', blocks: [
      (type: 'h3', text: '帳號建立', items: []),
      (type: 'p', text: '使用本服務須建立帳號。登入方式包括 Passkey、Google，以及網頁與 iOS App 上的 Apple 登入。可用方式及新帳號的註冊資格依服務設定而定。', items: []),
      (type: 'h3', text: '帳號安全', items: []),
      (type: 'ul', text: '', items: [
        '請妥善保管您用於登入的第三方服務帳號與 Passkey，不得與他人共用。',
        '若發現帳號遭未授權使用，請立即聯絡第三方服務提供者與系統管理員。',
        '您對以您帳號名義發生的所有操作負完全責任。',
      ]),
      (type: 'h3', text: '帳號資格', items: []),
      (type: 'p', text: '本服務由管理員決定是否開放公開註冊。管理員有權在任何時候停用或刪除任何帳號。', items: []),
    ]),
    (title: '使用者責任', blocks: [
      (type: 'p', text: '使用本服務時，您同意：', items: []),
      (type: 'ul', text: '', items: [
        '輸入真實、準確的財務資料，並自行負責輸入資料的正確性。',
        '可定期從設定頁匯出 CSV、Excel 或個人資料包，留存自己可匯出的資料。個人資料包沒有加密，請妥善保管。',
        '遵守適用法律法規，不將本服務用於任何非法目的。',
        '不干擾其他使用者的正常使用。',
      ]),
    ]),
    (title: '禁止行為', blocks: [
      (type: 'p', text: '使用本服務時，嚴格禁止以下行為：', items: []),
      (type: 'ul', text: '', items: [
        '嘗試未授權存取系統、資料庫或其他使用者資料。',
        '未經管理員書面授權進行滲透測試、漏洞掃描或安全測試。',
        '發送超出正常使用範圍的大量自動化請求。',
        '繞過身份驗證、速率限制或其他安全機制。',
        '上傳含惡意程式碼、病毒或有害內容的資料。',
        '使用本服務從事洗錢、逃稅或任何違法財務活動紀錄。',
        '冒充他人身份建立帳號。',
      ]),
      (type: 'warning', text: '違反上述禁止行為將導致帳號立即終止，情節嚴重者管理員保留追究法律責任的權利。', items: []),
    ]),
    (title: '資料所有權', blocks: [
      (type: 'h3', text: '您的資料', items: []),
      (type: 'p', text: '本服務不主張擁有您提供的財務資料。個人帳本由帳號本人管理；共享帳本的存取、管理及移交依帳本角色與權限而定。', items: []),
      (type: 'h3', text: '資料可攜性', items: []),
      (type: 'p', text: '可在資料匯出頁取得支援的 CSV 與 Excel 資料，或使用個人資料包搬移個人資料。個人資料包沒有加密，請妥善保管。整庫備份由具備權限的管理員操作。', items: []),
      (type: 'h3', text: '資料刪除', items: []),
      (type: 'p', text: '刪除帳號會移除帳號與個人帳本資料。若您擁有共享帳本，須先移交給其他成員或刪除該帳本。保留的共享帳本及其活動紀錄可供其餘成員依權限存取。請在刪除前匯出所需資料。', items: []),
      (type: 'h3', text: '伺服器儲存', items: []),
      (type: 'p', text: '您的資料儲存於管理員提供的伺服器上。管理員有義務採取合理措施保護資料安全，但不對因不可抗力、硬體故障或其他意外情況造成的資料遺失負責。', items: []),
    ]),
    (title: '服務可用性', blocks: [
      (type: 'p', text: '本服務以「現狀」提供，不保證服務的持續可用性。伺服器維護、網路故障、系統更新或不可抗力事件都可能導致服務中斷。', items: []),
      (type: 'h3', text: '外部服務依賴', items: []),
      (type: 'p', text: '本服務部分功能依賴第三方 API，例如 TWSE 股價、匯率 API、登入服務等。相關功能可能因第三方服務中斷而暫時無法使用。', items: []),
    ]),
    (title: '免責聲明', blocks: [
      (type: 'warning', text: '本服務不提供投資建議。股票價格、損益計算、資產報表等資料僅作為個人記帳與追蹤用途，不構成任何投資建議或財務諮詢意見。', items: []),
      (type: 'p', text: '本服務不承擔因投資決策、第三方資料準確性、稅務合規、資料遺失或間接損失所造成的責任。', items: []),
    ]),
    (title: '責任限制', blocks: [
      (type: 'p', text: '在適用法律允許的最大範圍內，本服務管理員對因使用或無法使用本服務所造成的任何直接、間接、附帶、特殊或懲罰性損害不承擔責任。', items: []),
      (type: 'p', text: '管理員的總體責任在任何情況下均不超過您在過去十二個月內為使用本服務所支付的費用；若本服務為免費提供，則責任上限為新臺幣一元。', items: []),
    ]),
    (title: '條款修改', blocks: [
      (type: 'p', text: '管理員保留隨時修改本服務條款的權利。重大變更將透過版本更新資訊或應用程式內通知告知使用者。', items: []),
      (type: 'p', text: '修改後繼續使用本服務，視為您接受更新後的條款；若您不同意，請停止使用本服務並刪除帳號。', items: []),
    ]),
    (title: '終止服務', blocks: [
      (type: 'h3', text: '使用者終止', items: []),
      (type: 'p', text: '可於帳號設定刪除帳號以終止使用。請先匯出所需資料，並依前述規則移交或刪除您擁有的共享帳本。', items: []),
      (type: 'h3', text: '管理員終止', items: []),
      (type: 'p', text: '管理員有權在違反服務條款、長期未使用、伺服器資源限制或服務整體關閉等情況終止帳號存取。', items: []),
    ]),
    (title: '聯絡方式', blocks: [
      (type: 'p', text: '若您對本服務條款有任何疑問，請透過帳號設定頁面中的意見回饋功能，或直接聯絡您的系統管理員。', items: []),
    ]),
  ],
  links: [
    (href: '/privacy', label: '隱私權政策'),
    (href: '/api-credits', label: 'API 使用與授權'),
    (href: '/', label: '返回首頁'),
  ],
);

const List<OutsideService> outsideServices = [
  (name: 'exchangerate-api.com', description: '依查詢幣別取得公開匯率。', url: 'https://www.exchangerate-api.com', attribution: null, category: 'data'),
  (name: 'IPinfo', description: '以登入來源 IP 查詢國家或地區，供安全稽核使用。', url: 'https://ipinfo.io/lite', attribution: 'IP address data is powered by IPinfo', category: 'data'),
  (name: 'TWSE 臺灣證券交易所', description: '查詢上市股價、除權息資料與股票名稱。', url: 'https://openapi.twse.com.tw', attribution: null, category: 'data'),
  (name: 'TPEx 證券櫃檯買賣中心', description: '查詢上櫃股票的報價及歷史行情。', url: 'https://www.tpex.org.tw/', attribution: null, category: 'data'),
  (name: 'Yahoo Finance', description: '查詢美股報價、公司名稱與現金股利。', url: 'https://finance.yahoo.com', attribution: null, category: 'data'),
  (name: 'Google Identity Services', description: '選用的 Google 登入與帳號綁定。', url: 'https://developers.google.com/identity/gsi/web', attribution: null, category: 'auth'),
  (name: 'SMTP（Nodemailer）', description: '使用部署者設定的 SMTP 伺服器寄送邀請、報表及測試信。', url: 'https://nodemailer.com', attribution: null, category: 'email'),
  (name: 'Resend', description: '透過 Resend 寄送邀請、報表及測試信。', url: 'https://resend.com', attribution: null, category: 'email'),
  (name: 'MEGA S4 Object Storage', description: '管理員可將加密的 .apb PostgreSQL 整庫備份上傳至 MEGA S4。', url: 'https://mega.io/zh-hant/objectstorage', attribution: null, category: 'backup'),
  (name: '發票存摺（Invos）', description: '您連上後，用您提供的唯讀金鑰取得電子發票。', url: 'https://apps.apple.com/app/id1276986959', attribution: null, category: 'data'),
  (name: 'Firebase Cloud Messaging', description: '傳送 Android App 的提醒通知，內容不含金額、帳戶、分類或股票名稱。', url: 'https://firebase.google.com/docs/cloud-messaging', attribution: null, category: 'push'),
  (name: 'Apple Push Notification service', description: '傳送 iPhone App 的提醒通知，內容不含金額、帳戶、分類或股票名稱。', url: 'https://developer.apple.com/notifications/', attribution: null, category: 'push'),
  (name: 'Cloudflare Turnstile', description: '啟用時，在登入和救回帳號前確認是真人操作。', url: 'https://www.cloudflare.com/products/turnstile/', attribution: null, category: 'protect'),
  (name: 'Google Play Integrity API', description: '確認 Android App 沒有被改過。', url: 'https://developer.android.com/google/play/integrity', attribution: null, category: 'protect'),
  (name: 'Sentry', description: '收集 App 的當機與效能診斷資料；部署者啟用時，也包含網站與伺服器。', url: 'https://sentry.io', attribution: null, category: 'protect'),
  (name: '使用 Apple 登入', description: '部署者完成所需設定後，可用於網站或 iOS 的登入與帳號綁定。也用於撤銷 Apple 授權。', url: 'https://developer.apple.com/sign-in-with-apple/', attribution: null, category: 'auth'),
];
