// 由 tools/generate-app-content.mjs 產生，不要手改。
typedef GuideLessonData = ({
  String id, String group, String title, String path, String web, String app,
  List<String> steps, String result, String scene, bool admin,
});

const guideLessons = <GuideLessonData>[
  (
    id: 'login', group: '入門與首頁', title: '登入自己的帳本',
    path: '/login', web: '登入頁', app: '開啟 App → 登入',
    steps: [
      '核對網頁網址或 App 顯示的伺服器網址',
      '選畫面提供的登入方式並完成驗證',
      '看到首頁後核對帳本名稱',
    ],
    result: '登入方式依站台設定與帳號已連結的方式而異。', scene: 'security', admin: false,
  ),
  (
    id: 'home', group: '入門與首頁', title: '讀懂首頁總覽',
    path: '/dashboard', web: '首頁', app: '首頁',
    steps: [
      '查看本月結餘或剩餘預算',
      '往下看近期付款與待辦',
      '點有連結的卡片查看明細',
    ],
    result: '先核對帳本與期間，再判讀首頁金額。', scene: 'home', admin: false,
  ),
  (
    id: 'customhome', group: '入門與首頁', title: '調整首頁卡片',
    path: '/dashboard', web: '首頁 → 編輯首頁', app: '首頁 → 編輯首頁',
    steps: [
      '打開編輯首頁',
      '調整卡片順序及顯示狀態',
      '完成後回首頁檢查排列',
    ],
    result: '把常用的區塊留在容易看到的位置。', scene: 'home', admin: false,
  ),
  (
    id: 'navigation', group: '入門與首頁', title: '找功能與調整快捷列',
    path: '/more', web: '側欄或手機版「更多」', app: '更多 → 功能搜尋／底部快捷',
    steps: [
      '打開「更多」查看功能分組',
      '用搜尋找「預算」或「報表」',
      '在手機版調整常用的底部快捷',
    ],
    result: '快捷列選項及位置依平台而異。', scene: 'tool', admin: false,
  ),
  (
    id: 'lunch', group: '記帳與帳戶', title: '記下第一筆午餐',
    path: '/finance/transactions', web: '上方「記一筆」', app: '底部「＋」',
    steps: [
      '選「支出」並輸入 120 元',
      '選現金與「餐飲 → 午餐」',
      '儲存後在交易清單核對',
    ],
    result: '預設個人帳本已備有現金與常用分類。', scene: 'lunch', admin: false,
  ),
  (
    id: 'income', group: '記帳與帳戶', title: '分開記收入和支出',
    path: '/finance/transactions', web: '上方「記一筆」', app: '底部「＋」',
    steps: [
      '切換到「收入」',
      '填金額、入帳帳戶與日期',
      '選收入分類後儲存',
    ],
    result: '薪水應列在收入，帳戶間移動用轉帳。', scene: 'lunch', admin: false,
  ),
  (
    id: 'transfer', group: '記帳與帳戶', title: '帳戶與轉帳',
    path: '/finance/accounts', web: '記一筆 → 轉帳', app: '底部「＋」→ 轉帳',
    steps: [
      '選「轉帳」',
      '選轉出、轉入帳戶及金額',
      '核對幣別與日期後儲存',
    ],
    result: '同一筆轉帳在交易清單呈現一列。', scene: 'transfer', admin: false,
  ),
  (
    id: 'accounts', group: '記帳與帳戶', title: '建立自己的銀行帳戶',
    path: '/finance/accounts', web: '帳戶 → 新增帳戶', app: '更多 → 帳戶 → 新增',
    steps: [
      '選帳戶類型與幣別',
      '填名稱及起始餘額',
      '儲存並核對帳戶列表',
    ],
    result: '起始餘額要與開始記帳當天的實際餘額一致。', scene: 'settings', admin: false,
  ),
  (
    id: 'card', group: '記帳與帳戶', title: '用信用卡帳戶記消費與繳款',
    path: '/finance/accounts', web: '帳戶 → 信用卡帳戶', app: '更多 → 帳戶 → 信用卡帳戶',
    steps: [
      '建立信用卡帳戶並核對結帳資料',
      '刷卡時在該帳戶記一筆支出',
      '繳款時從銀行轉到信用卡帳戶',
    ],
    result: '消費日已算過支出，繳款只沖銷負債。', scene: 'transfer', admin: false,
  ),
  (
    id: 'attachment', group: '記帳與帳戶', title: '替交易留存收據',
    path: '/finance/transactions', web: '交易 → 清單 → 交易明細', app: '交易清單 → 交易明細',
    steps: [
      '打開要補資料的交易',
      '在附件區選取收據檔案',
      '儲存後回明細確認附件可開啟',
    ],
    result: '先核對收據與交易金額，避免把附件放到另一筆。', scene: 'data', admin: false,
  ),
  (
    id: 'offline', group: '記帳與帳戶', title: '離線新增交易與同步',
    path: '/finance/transactions', web: '先在線上開交易頁 → 記一筆', app: '登入後底部「＋」→ 記一筆',
    steps: [
      '先開啟可用的記帳畫面',
      '離線時新增並確認已暫存',
      '連線後查看同步狀態和交易清單',
    ],
    result: '遇到不確定或未同步狀態時，先找原紀錄再重試。', scene: 'notice', admin: false,
  ),
  (
    id: 'drafts', group: '記帳與帳戶', title: '處理手機草稿',
    path: '/finance/transactions', web: '離線佇列由原瀏覽器處理', app: '記帳 → 草稿',
    steps: [
      '打開這支手機的草稿',
      '核對原始內容與帳本',
      '補齊資料後儲存或依提示重試',
    ],
    result: '草稿與已入帳交易分開，請以交易清單核對。', scene: 'notice', admin: false,
  ),
  (
    id: 'categories', group: '記帳與帳戶', title: '整理支出分類',
    path: '/finance/categories', web: '設定 → 分類', app: '更多 → 分類',
    steps: [
      '選收入或支出',
      '新增分類或指定上層分類',
      '由新增交易表單確認選得到',
    ],
    result: '刪除有交易的分類前，先檢視移轉到其他分類的選項。', scene: 'settings', admin: false,
  ),
  (
    id: 'tags', group: '記帳與帳戶', title: '用標籤追蹤同一件事',
    path: '/finance/tags', web: '設定 → 標籤', app: '更多 → 標籤',
    steps: [
      '建立一個標籤如「旅行」',
      '編輯一筆交易並加入標籤',
      '回交易清單依標籤篩選',
    ],
    result: '標籤能跨分類整理同一活動的交易。', scene: 'settings', admin: false,
  ),
  (
    id: 'searchtx', group: '交易明細與對帳', title: '篩出要找的交易',
    path: '/finance/transactions', web: '交易 → 清單 → 篩選', app: '交易清單 → 篩選',
    steps: [
      '先選月份或日期區間',
      '按需求加上帳戶、分類或關鍵字',
      '點符合條件的交易查看明細',
    ],
    result: '清除篩選後會回到較廣的資料範圍。', scene: 'report', admin: false,
  ),
  (
    id: 'edittx', group: '交易明細與對帳', title: '更正交易並核對結果',
    path: '/finance/transactions', web: '交易 → 清單 → 交易明細', app: '交易清單 → 交易明細',
    steps: [
      '從清單點開要更正的一筆',
      '核對後修改日期、金額或分類',
      '儲存並回清單確認',
    ],
    result: '若交易有 AI 標記，請先核對來源及畫面上的還原選項。', scene: 'lunch', admin: false,
  ),
  (
    id: 'batch', group: '交易明細與對帳', title: '批次整理交易',
    path: '/finance/transactions', web: '交易 → 清單 → 選取多筆', app: '交易清單 → 多選',
    steps: [
      '加上日期或分類篩選',
      '勾選要一起處理的交易',
      '確認選取範圍後批次修改',
    ],
    result: '批次刪除前逐筆核對，避免處理到同一天的其他交易。', scene: 'data', admin: false,
  ),
  (
    id: 'calendar', group: '交易明細與對帳', title: '在行事曆查某天的收支',
    path: '/finance/calendar', web: '交易 → 行事曆', app: '更多 → 行事曆',
    steps: [
      '切換到想看的月份',
      '點選日期查看當日活動',
      '核對交易、固定收支或股利',
    ],
    result: '用日期回查時，記得核對是否切到正確帳本。', scene: 'calendar', admin: false,
  ),
  (
    id: 'invoice', group: '交易明細與對帳', title: '同步與配對發票',
    path: '/finance/invoices', web: '交易 → 發票', app: '更多 → 發票',
    steps: [
      '依畫面提示連接發票存摺',
      '同步當期或選擇期別',
      '在未綁定清單挑選對應支出',
    ],
    result: '只有符合條件的收支會自動配對，其他要手動核對。', scene: 'invoice', admin: false,
  ),
  (
    id: 'items', group: '交易明細與對帳', title: '替發票品項分別分類',
    path: '/finance/invoices', web: '交易 → 發票 → 發票明細', app: '更多 → 發票 → 發票明細',
    steps: [
      '打開已綁定的發票',
      '為需要的品項選分類',
      '核對實付與分攤結果',
    ],
    result: '可選回沿用原交易分類。全額禮券也可在明細標記。', scene: 'invoice', admin: false,
  ),
  (
    id: 'reconcile', group: '交易明細與對帳', title: '用銀行或卡片對帳單對帳',
    path: '/finance/reconciliation', web: '交易 → 對帳', app: '更多 → 對帳',
    steps: [
      '選要核對的帳戶',
      '匯入對帳單並檢視預覽',
      '檢查候選配對與未配對的項目',
    ],
    result: '先以對帳單核對金額、日期，再確認差異。', scene: 'data', admin: false,
  ),
  (
    id: 'invest', group: '投資', title: '投資與持股',
    path: '/stocks/portfolio', web: '投資 → 持股', app: '更多 → 投資 → 持股',
    steps: [
      '查看持股與整體市值',
      '核對每檔的股數、成本與現價',
      '點想查看的標的',
    ],
    result: '現價用來估算市值和未實現損益。', scene: 'invest', admin: false,
  ),
  (
    id: 'investtrades', group: '投資', title: '記錄一筆買進或賣出',
    path: '/stocks/transactions', web: '投資 → 交易', app: '更多 → 投資 → 交易',
    steps: [
      '選標的、交易方向和日期',
      '填股數、價格及交割帳戶',
      '核對手續費和交易稅後儲存',
    ],
    result: '美股交易可依實際成交填小數股數。', scene: 'invest', admin: false,
  ),
  (
    id: 'dividends', group: '投資', title: '核對股利與實際入帳',
    path: '/stocks/dividends', web: '投資 → 股利', app: '更多 → 投資 → 股利',
    steps: [
      '選標的或期間查看股利',
      '核對發放日與股利形式',
      '查看已對應的入款帳戶',
    ],
    result: '股利公告日期與實際入帳日期可能不同。', scene: 'invest', admin: false,
  ),
  (
    id: 'realized', group: '投資', title: '查看賣出後的損益',
    path: '/stocks/realized', web: '投資 → 損益', app: '更多 → 投資 → 損益',
    steps: [
      '選期間或切換總計',
      '找一筆已賣出的交易',
      '核對取得成本與交易費用',
    ],
    result: '實現損益以賣出的部位及先進先出成本計算。', scene: 'invest', admin: false,
  ),
  (
    id: 'performance', group: '投資', title: '比較投資期間績效',
    path: '/stocks/performance', web: '投資 → 績效', app: '更多 → 投資 → 績效',
    steps: [
      '開啟績效並選期間',
      '檢視期間走勢與進出金',
      '回交易紀錄核對大幅變動',
    ],
    result: '解讀走勢時要一起看投入與取回的資金。', scene: 'invest', admin: false,
  ),
  (
    id: 'dca', group: '投資', title: '檢查定期定額計畫',
    path: '/stocks/settings', web: '投資 → 定期定額', app: '更多 → 投資 → 定期定額',
    steps: [
      '新增或開啟既有計畫',
      '核對標的、日期、金額與扣款帳戶',
      '存好後檢查下一次日期',
    ],
    result: '台股計畫遇休市會順延，請核對實際執行紀錄。', scene: 'invest', admin: false,
  ),
  (
    id: 'budget', group: '預算與規劃', title: '設定一個月的餐飲預算',
    path: '/finance/budget', web: '規劃 → 預算', app: '更多 → 預算',
    steps: [
      '確認要管理的月份',
      '替餐飲設定 3000 元上限',
      '比較實際支出與剩餘金額',
    ],
    result: '只有示範午餐一筆支出時，還可用 2880 元。', scene: 'budget', admin: false,
  ),
  (
    id: 'goals', group: '預算與規劃', title: '訂一個存錢目標',
    path: '/finance/goals', web: '規劃 → 目標與貸款', app: '更多 → 目標與貸款',
    steps: [
      '進入目標區並新增目標',
      '設定名稱及目標金額',
      '之後更新進度並查看預估達成日',
    ],
    result: '預估會隨實際儲蓄速度變動。', scene: 'goal', admin: false,
  ),
  (
    id: 'loan', group: '預算與規劃', title: '試算每期本金與利息',
    path: '/finance/goals', web: '規劃 → 目標與貸款 → 貸款', app: '更多 → 目標與貸款 → 貸款',
    steps: [
      '在貸款區新增計畫或開啟試算',
      '依合約填本金、利率、期數和起日',
      '檢視還款表的本金與利息',
    ],
    result: '還款表屬於規劃，實際繳款以銀行資料為準。', scene: 'goal', admin: false,
  ),
  (
    id: 'recurring', group: '預算與規劃', title: '固定收支',
    path: '/finance/recurring', web: '規劃 → 固定收支', app: '更多 → 固定收支',
    steps: [
      '新增一筆固定支出或收入',
      '選帳戶、金額、頻率和起日',
      '儲存後核對下一次入帳日',
    ],
    result: '既有固定收支到期後才依規則入帳。', scene: 'recurring', admin: false,
  ),
  (
    id: 'report', group: '報表與分析', title: '查這個月花在哪裡',
    path: '/finance/reports', web: '分析 → 報表', app: '更多 → 報表',
    steps: [
      '把期間設為本月',
      '在分類統計找「餐飲」',
      '點分類查看相符的交易',
    ],
    result: '可搭配前段等長期間，找出差異最大的分類。', scene: 'report', admin: false,
  ),
  (
    id: 'heatmap', group: '報表與分析', title: '用收支熱力圖找花費高的日子',
    path: '/finance/reports', web: '分析 → 報表 → 熱力圖', app: '更多 → 熱力圖',
    steps: [
      '開啟收支熱力圖',
      '切到要看的期間',
      '選日期回看當日金額與資料',
    ],
    result: '顏色深淺用來比較分布，準確金額以標示為準。', scene: 'calendar', admin: false,
  ),
  (
    id: 'yearly', group: '報表與分析', title: '用年度月表比較各月收支',
    path: '/finance/info-board', web: '分析 → 年度月表', app: '更多 → 年度月表',
    steps: [
      '選擇要看的年份',
      '橫向比較各月金額',
      '核對月份及項目的小計',
    ],
    result: '年表適合察看季節性支出與收入分布。', scene: 'report', admin: false,
  ),
  (
    id: 'settings', group: '帳號、偏好與協作', title: '調整主題與金額顯示',
    path: '/settings', web: '設定 → 總覽', app: '更多 → 帳號與偏好',
    steps: [
      '選淺色、深色或跟隨系統',
      '確認金額與股市紅綠顯示偏好',
      '回首頁核對顯示',
    ],
    result: '在外面使用時可暫時隱藏金額。', scene: 'settings', admin: false,
  ),
  (
    id: 'security', group: '帳號、偏好與協作', title: '新增備用登入方式',
    path: '/settings/account', web: '設定 → 帳號 → 登入方式', app: '更多 → 帳號與偏好 → 登入方式',
    steps: [
      '打開登入方式',
      '依站台選項新增 Passkey 或連結帳號',
      '在裝置上完成確認並檢查列表',
    ],
    result: '移除舊登入方式前，先確認自己仍能登入。', scene: 'security', admin: false,
  ),
  (
    id: 'recovery', group: '帳號、偏好與協作', title: '準備復原碼與管理裝置',
    path: '/settings/account', web: '設定 → 帳號 → 帳號安全', app: '更多 → 帳號與偏好 → 帳號安全',
    steps: [
      '查看復原碼設定並依提示驗證',
      '將復原碼存於安全的私人位置',
      '核對登入裝置並移除不認得的裝置',
    ],
    result: 'Web 可從登入頁開啟帳號復原，請按提示使用復原碼。', scene: 'security', admin: false,
  ),
  (
    id: 'deleteaccount', group: '帳號、偏好與協作', title: '確認刪除帳號前的處理',
    path: '/settings/account', web: '設定 → 帳號 → 刪除帳號', app: '更多 → 帳號與偏好 → 刪除帳號',
    steps: [
      '先匯出要保留的個人資料',
      '處理自己擁有的共享帳本',
      '開啟刪除帳號並閱讀確認說明',
    ],
    result: '此操作不可復原，讀完影響再決定是否確認。', scene: 'security', admin: false,
  ),
  (
    id: 'people', group: '帳號、偏好與協作', title: '建立並切換共享帳本',
    path: '/settings/ledgers', web: '設定 → 帳本與成員', app: '帳本選單 → 帳本管理',
    steps: [
      '新增一個共享帳本',
      '邀請成員並選可編輯或唯讀',
      '切換到共享帳本並檢查名稱',
    ],
    result: '共享帳本從空白開始，個人交易不會搬過去。', scene: 'people', admin: false,
  ),
  (
    id: 'roles', group: '帳號、偏好與協作', title: '管理成員權限與邀請',
    path: '/settings/ledgers', web: '設定 → 帳本與成員 → 帳本明細', app: '帳本選單 → 帳本管理 → 帳本明細',
    steps: [
      '開啟自己擁有的帳本',
      '檢查邀請、編輯者和檢視者名單',
      '更新角色或查看近期活動',
    ],
    result: '擁有者要離開前，先移交或依提示處理帳本。', scene: 'people', admin: false,
  ),
  (
    id: 'notifications', group: '帳號、偏好與協作', title: '設定報表排程與通知',
    path: '/settings/notifications', web: '設定 → 通知', app: '更多 → 帳號與偏好 → 報表寄送',
    steps: [
      '查看站台可用的通知方式',
      '開啟寄送報表並選頻率與時間',
      '儲存後回列表檢查排程',
    ],
    result: '排程須有可用的寄信服務才能投遞。', scene: 'notice', admin: false,
  ),
  (
    id: 'phone', group: '帳號、偏好與協作', title: '讓 App 接收手機通知',
    path: '/settings/notifications', web: '設定 → 通知', app: '更多 → 帳號與偏好 → 手機通知',
    steps: [
      '在要接收的手機開啟通知設定',
      '開啟「在這支手機通知我」',
      '依系統提示授權並核對狀態',
    ],
    result: '推播是否可用取決於站台設定、平台及系統授權。', scene: 'notice', admin: false,
  ),
  (
    id: 'widget', group: '帳號、偏好與協作', title: '管理 iPhone 小工具的金額',
    path: '', web: '這項設定在 iPhone App', app: '更多 → 帳號與偏好 → 桌面小工具隱藏金額',
    steps: [
      '先確認 iPhone 已加入 AssetPilot 小工具',
      '在帳號與偏好切換小工具隱藏金額',
      '回 iPhone 主畫面檢查結果',
    ],
    result: '小工具與 App 內的金額隱藏設定各自管理。', scene: 'settings', admin: false,
  ),
  (
    id: 'capture', group: '帳號、偏好與協作', title: '檢查 iPhone 通知記帳草稿',
    path: '', web: '這項功能在支援的 iPhone 設定', app: '更多 → 帳號與偏好 → 手機通知自動記帳',
    steps: [
      '閱讀辨識設定並依提示啟用',
      '依 App 指引設定 iOS 捷徑動作',
      '從通知草稿核對資料再確認入帳',
    ],
    result: '須支援的 iOS 版本與站台服務，草稿仍需自己確認。', scene: 'notice', admin: false,
  ),
  (
    id: 'import', group: '匯入匯出與整合', title: '匯入與對帳',
    path: '/settings/export', web: '設定 → 匯入匯出', app: '更多 → 匯入匯出',
    steps: [
      '選匯入種類及檔案',
      '預覽時核對日期、幣別和重複列',
      '修正問題後才確認匯入',
    ],
    result: '先核對目前帳本，避免把個人資料匯到共享帳本。', scene: 'import', admin: false,
  ),
  (
    id: 'export', group: '匯入匯出與整合', title: '下載交易或準備搬遷',
    path: '/settings/export', web: '設定 → 匯入匯出', app: '更多 → 匯入匯出',
    steps: [
      '選要下載的資料種類或搬遷功能',
      '依畫面指定格式及可用範圍',
      '打開下載檔核對內容並妥善保存',
    ],
    result: '一般表格和搬遷檔用途不同，保存時留意檔案含個人財務資料。', scene: 'data', admin: false,
  ),
  (
    id: 'ai', group: '匯入匯出與整合', title: '連接並管理 AI 工具',
    path: '/settings/mcp', web: '設定 → AI 工具', app: '更多 → AI 工具',
    steps: [
      '打開 AI 工具並按指引連接',
      '確認授權畫面選的是正確站台和帳本',
      '回連線清單檢查權限',
    ],
    result: '不用的連線可中斷，寫入權限按需要個別開啟。', scene: 'tool', admin: false,
  ),
  (
    id: 'api', group: '匯入匯出與整合', title: '檢查 API 權限與 Webhook',
    path: '/settings/api-integration', web: '設定 → API 整合', app: '更多 → API 整合',
    steps: [
      '打開整合頁並查看可用權限',
      '只選自動化需要的資料與事件',
      '從列表檢查整合狀態',
    ],
    result: '憑證應保管在私人位置，停用的整合應撤銷。', scene: 'tool', admin: false,
  ),
  (
    id: 'pwa', group: '匯入匯出與整合', title: '把網頁加入手機主畫面',
    path: '/more', web: '手機瀏覽器選單 → 加入主畫面或安裝', app: '直接開啟 iOS／Android App',
    steps: [
      '在手機瀏覽器打開站台',
      '依瀏覽器選單加入主畫面',
      '由圖示開啟並核對站台網址',
    ],
    result: '網頁安裝版的通知、離線與原生 App 能力依平台而異。', scene: 'tool', admin: false,
  ),
  (
    id: 'about', group: '匯入匯出與整合', title: '查版本、隱私與資料來源',
    path: '/api-credits', web: '版本資訊／API 使用與授權／網站頁尾', app: '更多 → 關於 → 版本資訊與隱私',
    steps: [
      '先查看目前版本及更新記錄',
      '開啟資料來源與授權了解用到的服務',
      '查看隱私或服務條款',
    ],
    result: '報問題時可附版本與平台，截圖先遮住帳本資訊。', scene: 'tool', admin: false,
  ),
  (
    id: 'adminusers', group: '管理後台', title: '管理使用者與註冊條件',
    path: '/settings/admin', web: '設定 → 管理後台 → 使用者與權限／註冊與登入', app: '更多 → 管理後台 → 使用者與權限／註冊與登入',
    steps: [
      '檢視角色及帳號狀態',
      '找出目前採用的註冊規則',
      '比對預期開放的對象',
    ],
    result: '管理員應依站台規則核對，教學不需輸入任何帳號資料。', scene: 'people', admin: true,
  ),
  (
    id: 'adminlog', group: '管理後台', title: '檢查登入紀錄與稽核事件',
    path: '/settings/admin', web: '設定 → 管理後台 → 登入紀錄／操作紀錄', app: '更多 → 管理後台 → 登入紀錄／操作紀錄',
    steps: [
      '選擇要查的時間範圍',
      '按狀態或事件類型篩選',
      '打開明細核對事件與結果',
    ],
    result: '以最小可用範圍查閱紀錄，勿把明細轉貼給他人。', scene: 'security', admin: true,
  ),
  (
    id: 'adminstocks', group: '管理後台', title: '檢視股價更新狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 股價更新', app: '更多 → 管理後台 → 股價更新',
    steps: [
      '打開股價管理並看狀態',
      '核對更新週期及最近一次結果',
      '遇失敗先查來源或執行記錄',
    ],
    result: '股價延遲時可以先核對市場與最後更新時間。', scene: 'invest', admin: true,
  ),
  (
    id: 'adminfiles', group: '管理後台', title: '查看附件與時區設定',
    path: '/settings/admin', web: '設定 → 管理後台 → 照片／伺服器時間', app: '更多 → 管理後台 → 照片／伺服器時間',
    steps: [
      '到附件相關區查看目前設定',
      '切到時間區核對站台時區',
      '用畫面標示比對排程的執行時間',
    ],
    result: '站台時區和帳本／個人時區需要分開核對。', scene: 'settings', admin: true,
  ),
  (
    id: 'adminemail', group: '管理後台', title: '檢視寄信與手機推播狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 寄信／推播', app: '更多 → 管理後台 → 寄信／推播',
    steps: [
      '開啟寄信區查看通道狀態',
      '切到推播區檢查平台狀態',
      '以站台核准的測試裝置核對投遞',
    ],
    result: '測試時使用合成內容，勿帶入使用者資料。', scene: 'notice', admin: true,
  ),
  (
    id: 'adminreports', group: '管理後台', title: '檢視系統報表排程',
    path: '/settings/admin', web: '設定 → 管理後台 → 報表寄送', app: '更多 → 管理後台 → 報表寄送',
    steps: [
      '開啟報表排程列表',
      '查看失敗或暫停項目',
      '點開詳情核對週期與結果',
    ],
    result: '遇投遞失敗先查看寄信服務狀態。', scene: 'report', admin: true,
  ),
  (
    id: 'adminai', group: '管理後台', title: '核對通知辨識服務狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 通知辨識', app: '更多 → 管理後台 → 通知辨識',
    steps: [
      '開啟辨識服務設定',
      '查看功能開關及連線狀態',
      '以頁面內建的合成通知測試',
    ],
    result: '保持測試資料為虛構內容，勿輸入真實付款通知。', scene: 'notice', admin: true,
  ),
  (
    id: 'adminbackup', group: '管理後台', title: '檢查備份時間及還原準備',
    path: '/settings/admin', web: '設定 → 管理後台 → 備份', app: '更多 → 管理後台 → 備份',
    steps: [
      '查看備份目的地狀態',
      '確認最新一次備份結果與時間',
      '依既有流程核對可還原性',
    ],
    result: '正式資料的還原應由管理員依維運流程處理。', scene: 'data', admin: true,
  ),
  (
    id: 'sitebackup', group: '管理後台', title: '查看整站備份與還原選項',
    path: '/settings/export', web: '設定 → 匯入匯出 → 整站備份', app: '更多 → 匯入匯出 → 整站備份',
    steps: [
      '以具有權限的管理員開啟匯入匯出',
      '在整站備份區查看現有備份選項',
      '核對雲端備份目的地及排程狀態',
    ],
    result: '整站備份不同於個人搬遷包，還原前先依站台流程確認。', scene: 'data', admin: true,
  ),
  (
    id: 'adminkeys', group: '管理後台', title: '檢視金鑰輪替與憑證狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 金鑰輪替／網站憑證', app: '更多 → 管理後台 → 金鑰輪替／網站憑證',
    steps: [
      '進入金鑰管理區查看輪替狀態',
      '切到憑證區查看部署狀態',
      '核對到期日及站台既有維運計畫',
    ],
    result: '只讀取狀態，避免把任何秘密值複製到教學或截圖。', scene: 'security', admin: true,
  ),
];
