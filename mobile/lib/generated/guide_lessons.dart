// 由 tools/generate-app-content.mjs 產生，不要手改。
typedef GuideLessonData = ({
  String id, String group, String title, String path, String web, String app,
  List<String> steps, String result, String scene, bool admin,
});

const guideLessons = <GuideLessonData>[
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
    id: 'join', group: '入門與首頁', title: '加入別人分享的帳本',
    path: '/settings/ledgers', web: '邀請信裡的連結，或首頁的邀請提醒', app: '邀請信裡的連結，或首頁的邀請提醒',
    steps: [
      '用收到邀請的那個信箱登入',
      '看清楚是哪本帳、你能做什麼，再按「加入帳本」',
      '要記自己的帳，按左上角的帳本名稱換回「個人帳本」',
    ],
    result: '「可編輯」的人能記帳，「只能看」的人不能改。你的個人帳本還是只有你看得到。', scene: 'people', admin: false,
  ),
  (
    id: 'navigation', group: '入門與首頁', title: '找不到功能時怎麼找',
    path: '/more', web: '手機點「更多」，電腦按左下角的帳號圖示', app: '更多 → 搜尋功能',
    steps: [
      '打「預算」「發票」這類字，直接找到那一頁',
      '在「更多」往下看，功能照用途分組',
      '手機底部那兩格，可以換成你常用的',
    ],
    result: '電腦按 Ctrl+K（Mac 按 ⌘K）也能搜尋。', scene: 'tool', admin: false,
  ),
  (
    id: 'lunch', group: '記帳與帳戶', title: '記下第一筆午餐',
    path: '/finance/transactions', web: '上方「記一筆」', app: '底部「＋」',
    steps: [
      '打金額，例如 120',
      '點「午餐」',
      '按「存好」',
    ],
    result: '帳戶會先用「現金」，常用的分類也放好了。記錯了，馬上按「復原」。', scene: 'lunch', admin: false,
  ),
  (
    id: 'income', group: '記帳與帳戶', title: '分開記收入和支出',
    path: '/finance/transactions', web: '上方「記一筆」', app: '底部「＋」',
    steps: [
      '切到「收入」',
      '打金額，選錢進了哪個帳戶',
      '選分類，按「存好」',
    ],
    result: '薪水記成收入。自己的帳戶之間搬錢，用「轉帳」。', scene: 'lunch', admin: false,
  ),
  (
    id: 'transfer', group: '記帳與帳戶', title: '帳戶與轉帳',
    path: '/finance/transactions', web: '記一筆 → 轉帳', app: '底部「＋」→ 轉帳',
    steps: [
      '切到「轉帳」',
      '選從哪裡轉出、轉到哪裡',
      '打金額，按「存好」',
    ],
    result: '轉帳不算收入也不算支出，交易清單上只會有一列。', scene: 'transfer', admin: false,
  ),
  (
    id: 'accounts', group: '記帳與帳戶', title: '加入銀行帳戶，填上有多少錢',
    path: '/finance/accounts', web: '帳戶 → 新增帳戶', app: '更多 → 帳戶 → 新增帳戶',
    steps: [
      '選類型和幣別',
      '取個名字，填「期初餘額」',
      '存好後，看總資產對不對',
    ],
    result: '期初餘額是開始記帳那天，帳戶裡有多少錢。', scene: 'settings', admin: false,
  ),
  (
    id: 'card', group: '記帳與帳戶', title: '信用卡：刷卡和繳卡費怎麼記',
    path: '/finance/accounts', web: '帳戶 → 還款', app: '更多 → 帳戶 → 記錄還款',
    steps: [
      '新增信用卡帳戶，選好「結帳日」',
      '刷卡那天，用這張卡記一筆支出',
      '繳卡費那天按「還款」，不要再記一筆支出',
    ],
    result: '刷卡那天已經算過支出了。繳費再記一次支出，就會重複。', scene: 'transfer', admin: false,
  ),
  (
    id: 'attachment', group: '記帳與帳戶', title: '替交易加上收據照片',
    path: '/finance/transactions', web: '交易 → 明細 → 加照片', app: '交易 → 加照片',
    steps: [
      '點一筆交易',
      '按「加照片」，拍照或從相簿選',
      '點縮圖，看看拍得清不清楚',
    ],
    result: '選好就會上傳，不用再存一次。只收照片，不收 PDF。', scene: 'data', admin: false,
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
    id: 'drafts', group: '記帳與帳戶', title: '沒網路時記的帳在哪裡',
    path: '/finance/transactions', web: '畫面下方的提示 → 看是哪幾筆', app: '更多 → 離線草稿',
    steps: [
      '看到「還沒入帳」或「沒有送出去」就點進去',
      '看內容對不對，可以先改',
      '連上網路後送出',
    ],
    result: '網頁連上網路會自己送出。App 的草稿要你按「送出」才會記。沒有草稿時不會出現這一項。', scene: 'notice', admin: false,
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
    path: '/finance/transactions', web: '交易 → 明細 → 更多篩選', app: '交易 → 篩選交易',
    steps: [
      '用店名、備註或金額找',
      '再選日期、帳戶或分類',
      '點要找的那一筆',
    ],
    result: '找不到時，先看日期是不是只選了「本月」。', scene: 'report', admin: false,
  ),
  (
    id: 'edittx', group: '交易明細與對帳', title: '更正交易並核對結果',
    path: '/finance/transactions', web: '交易 → 明細 → 編輯這筆', app: '交易 → 編輯這筆',
    steps: [
      '點要改的那一筆',
      '按「編輯這筆」，改日期、金額或分類',
      '按「存好修改」',
    ],
    result: '轉帳的金額和帳戶不能直接改，要刪掉再記一次。', scene: 'lunch', admin: false,
  ),
  (
    id: 'batch', group: '交易明細與對帳', title: '批次整理交易',
    path: '/finance/transactions', web: '交易 → 明細 → 選取', app: '交易 → 選取',
    steps: [
      '按「選取」，或在電腦的清單上直接勾',
      '勾好要一起改的交易',
      '選要改分類、標籤、日期，還是刪除',
    ],
    result: '刪掉後救不回來，按下去以前先看一次筆數。', scene: 'data', admin: false,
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
    id: 'invoice', group: '交易明細與對帳', title: '讓發票自動對到支出',
    path: '/finance/invoices', web: '交易 → 發票', app: '更多 → 發票',
    steps: [
      '第一次先按「發票設定」，連上發票存摺',
      '選一期，按「更新發票」',
      '在「待確認」選每一張是哪一筆支出',
    ],
    result: '同一天、同金額的支出會自動綁好。發票只在個人帳本，共用帳本的人看不到。', scene: 'invoice', admin: false,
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
      '選銀行下載的明細檔，再選是哪個帳戶',
      '看讀到幾筆，按「開始比對」',
      '把漏記的、多記的一筆一筆處理掉',
    ],
    result: '比對時不會改到你的帳，要改哪一筆由你決定。', scene: 'data', admin: false,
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
    id: 'budget', group: '預算與規劃', title: '設定這個月想花多少',
    path: '/finance/budget', web: '規劃 → 預算', app: '更多 → 預算',
    steps: [
      '按「設定預算」，選「只設總預算」',
      '填這個月想花多少，存好',
      '回首頁看「還能花」',
    ],
    result: '首頁的「還能花」看的是總預算。餐飲、交通這些分類的上限，之後想要再加。', scene: 'budget', admin: false,
  ),
  (
    id: 'goals', group: '預算與規劃', title: '訂一個存錢目標',
    path: '/finance/goals', web: '規劃 → 目標與貸款', app: '更多 → 目標與貸款',
    steps: [
      '按「新增目標」，填名稱和目標金額',
      '選「看帳戶餘額」或「看分類支出」，進度才會動',
      '存好後，看每個月要存多少',
    ],
    result: '進度會自己更新。沒有選從哪裡看的話，會一直停在 0。', scene: 'goal', admin: false,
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
    id: 'recurring', group: '預算與規劃', title: '房租、訂閱自動記帳',
    path: '/finance/recurring', web: '規劃 → 固定收支', app: '更多 → 固定收支',
    steps: [
      '按「新增固定收支」，選支出或收入',
      '填金額、多久一次、從哪天開始',
      '看接下來會記在哪幾天，對了再存好',
    ],
    result: '時間到就自動記好。這個月還沒扣的固定支出，會先從「還能花」扣下來。', scene: 'recurring', admin: false,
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
    result: '這一頁只看你的個人帳本，換到共用帳本也不會變。', scene: 'report', admin: false,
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
    path: '/settings/account', web: '設定 → 帳號 → 登入方式', app: '更多 → 帳號與偏好 → 帳號與安全 → 登入方式',
    steps: [
      '看現在有幾種登入方式',
      '新增一把 Passkey，或綁定 Google',
      '回到清單，看新的那一種有沒有出現',
    ],
    result: '在 App 新增 Passkey 會先打開瀏覽器。移除舊的以前，先確定另一種登得進來。', scene: 'security', admin: false,
  ),
  (
    id: 'recovery', group: '帳號、偏好與協作', title: '存好復原碼，手機弄丟也進得來',
    path: '/settings/account', web: '設定 → 帳號 → 復原碼', app: '更多 → 帳號與偏好 → 帳號與安全 → 復原碼',
    steps: [
      '按「產生復原碼」',
      '印出來或放進密碼管理工具，不要只存在這台裝置',
      '在「登入中的裝置」把不認得的登出',
    ],
    result: '手機弄丟時，到登入頁點「登不進去？」，用一組復原碼救回帳號。每組只能用一次。', scene: 'security', admin: false,
  ),
  (
    id: 'deleteaccount', group: '帳號、偏好與協作', title: '刪除帳號以前',
    path: '/settings/account', web: '設定 → 帳號 → 刪除我的帳號', app: '更多 → 帳號與偏好 → 帳號與安全 → 刪除我的帳號',
    steps: [
      '到「匯出與備份」下載要留的資料',
      '自己擁有的共用帳本，先交給別人或刪掉',
      '按「刪除我的帳號」，看完會發生什麼事再決定',
    ],
    result: '刪掉後救不回來。', scene: 'security', admin: false,
  ),
  (
    id: 'people', group: '帳號、偏好與協作', title: '建立共用帳本，邀請家人',
    path: '/settings/ledgers', web: '設定 → 帳本與成員 → 建立共用帳本', app: '更多 → 切換帳本 → 建立共用帳本',
    steps: [
      '按「建立共用帳本」，取個名字，例如「我們家」',
      '按「邀請成員」，填對方的信箱，選「可編輯」或「只能看」',
      '不用等對方加入，現在就能開始記',
    ],
    result: '新帳本會先放好常用分類和「現金」帳戶。你個人帳本裡的帳不會搬過去。', scene: 'people', admin: false,
  ),
  (
    id: 'roles', group: '帳號、偏好與協作', title: '改成員權限、重寄或收回邀請',
    path: '/settings/ledgers', web: '設定 → 帳本與成員 → 成員', app: '更多 → 切換帳本 → 成員',
    steps: [
      '在「我的帳本」點那一本',
      '點一位成員，改成「可編輯」或「只能看」',
      '在「等對方加入」重寄或收回邀請',
    ],
    result: '只有擁有者能改。擁有者要離開，要先把帳本交給別人。', scene: 'people', admin: false,
  ),
  (
    id: 'notifications', group: '帳號、偏好與協作', title: '定期把報表寄到信箱',
    path: '/settings/notifications', web: '設定 → 通知 → 定期寄送報表', app: '更多 → 帳號與偏好 → 定期寄送報表',
    steps: [
      '按「新增寄送」',
      '選每天、每週或每個月，和幾點寄',
      '存好後，看下次什麼時候寄',
    ],
    result: '這個網站要先設定好寄信，報表才寄得出去。', scene: 'notice', admin: false,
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
    id: 'capture', group: '帳號、偏好與協作', title: '用刷卡通知記帳（iPhone）',
    path: '', web: '只有 iPhone App 有', app: '更多 → 帳號與偏好 → 從消費通知建立草稿',
    steps: [
      '看完會分享哪些內容，再同意啟用',
      '照畫面在「捷徑」加上自動化',
      '收到通知後，回來看草稿對不對，再記帳',
    ],
    result: '通知只會變成草稿，要你按了才會記。', scene: 'notice', admin: false,
  ),
  (
    id: 'import', group: '匯入匯出與整合', title: '把以前的紀錄搬進來',
    path: '/settings/export', web: '設定 → 匯入匯出', app: '更多 → 匯入匯出',
    steps: [
      '在原本的 App 或試算表匯出 CSV',
      '選這個檔案，看會新增幾筆、欄位對不對',
      '按「匯入」',
    ],
    result: '帳上已經有的會略過，不會變兩筆。按下「匯入」以前都不會改到帳。', scene: 'import', admin: false,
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
    path: '/settings/api-integration', web: '設定 → API 與 Webhook', app: '更多 → API 與 Webhook',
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
    path: '/api-credits', web: '更多 → 版本資訊', app: '更多 → 版本資訊',
    steps: [
      '先查看目前版本及更新記錄',
      '開啟資料來源與授權了解用到的服務',
      '查看隱私或服務條款',
    ],
    result: '報問題時可附版本與平台，截圖先遮住帳本資訊。', scene: 'tool', admin: false,
  ),
  (
    id: 'adminusers', group: '管理後台', title: '管理使用者與註冊條件',
    path: '/settings/admin', web: '設定 → 管理後台 → 使用者與權限／註冊與登入', app: '更多 → 帳號與偏好 → 管理後台 → 使用者與權限／註冊與登入',
    steps: [
      '檢視角色及帳號狀態',
      '找出目前採用的註冊規則',
      '比對預期開放的對象',
    ],
    result: '管理員應依站台規則核對，教學不需輸入任何帳號資料。', scene: 'people', admin: true,
  ),
  (
    id: 'adminlog', group: '管理後台', title: '檢查登入紀錄與稽核事件',
    path: '/settings/admin', web: '設定 → 管理後台 → 登入紀錄／操作紀錄', app: '更多 → 帳號與偏好 → 管理後台 → 登入紀錄／操作紀錄',
    steps: [
      '選擇要查的時間範圍',
      '按狀態或事件類型篩選',
      '打開明細核對事件與結果',
    ],
    result: '以最小可用範圍查閱紀錄，勿把明細轉貼給他人。', scene: 'security', admin: true,
  ),
  (
    id: 'adminstocks', group: '管理後台', title: '檢視股價更新狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 股價更新', app: '更多 → 帳號與偏好 → 管理後台 → 股價更新',
    steps: [
      '打開股價管理並看狀態',
      '核對更新週期及最近一次結果',
      '遇失敗先查來源或執行記錄',
    ],
    result: '股價延遲時可以先核對市場與最後更新時間。', scene: 'invest', admin: true,
  ),
  (
    id: 'adminfiles', group: '管理後台', title: '查看附件與時區設定',
    path: '/settings/admin', web: '設定 → 管理後台 → 照片／伺服器時間', app: '更多 → 帳號與偏好 → 管理後台 → 照片／伺服器時間',
    steps: [
      '到附件相關區查看目前設定',
      '切到時間區核對站台時區',
      '用畫面標示比對排程的執行時間',
    ],
    result: '站台時區和帳本／個人時區需要分開核對。', scene: 'settings', admin: true,
  ),
  (
    id: 'adminemail', group: '管理後台', title: '檢視寄信與手機推播狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 寄信／推播', app: '更多 → 帳號與偏好 → 管理後台 → 寄信／推播',
    steps: [
      '開啟寄信區查看通道狀態',
      '切到推播區檢查平台狀態',
      '以站台核准的測試裝置核對投遞',
    ],
    result: '測試時使用合成內容，勿帶入使用者資料。', scene: 'notice', admin: true,
  ),
  (
    id: 'adminreports', group: '管理後台', title: '檢視系統報表排程',
    path: '/settings/admin', web: '設定 → 管理後台 → 報表寄送', app: '更多 → 帳號與偏好 → 管理後台 → 報表寄送',
    steps: [
      '開啟報表排程列表',
      '查看失敗或暫停項目',
      '點開詳情核對週期與結果',
    ],
    result: '遇投遞失敗先查看寄信服務狀態。', scene: 'report', admin: true,
  ),
  (
    id: 'adminai', group: '管理後台', title: '核對通知辨識服務狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 通知辨識', app: '更多 → 帳號與偏好 → 管理後台 → 通知辨識',
    steps: [
      '開啟辨識服務設定',
      '查看功能開關及連線狀態',
      '以頁面內建的合成通知測試',
    ],
    result: '保持測試資料為虛構內容，勿輸入真實付款通知。', scene: 'notice', admin: true,
  ),
  (
    id: 'adminbackup', group: '管理後台', title: '檢查備份時間及還原準備',
    path: '/settings/admin', web: '設定 → 管理後台 → 備份', app: '更多 → 帳號與偏好 → 管理後台 → 備份',
    steps: [
      '查看備份目的地狀態',
      '確認最新一次備份結果與時間',
      '依既有流程核對可還原性',
    ],
    result: '正式資料的還原應由管理員依維運流程處理。', scene: 'data', admin: true,
  ),
  (
    id: 'sitebackup', group: '管理後台', title: '查看整站備份與還原選項',
    path: '/settings/export', web: '設定 → 匯入匯出 → 備份整個網站', app: '更多 → 匯入匯出 → 備份整個網站',
    steps: [
      '以具有權限的管理員開啟匯入匯出',
      '在整站備份區查看現有備份選項',
      '核對雲端備份目的地及排程狀態',
    ],
    result: '整站備份不同於個人搬遷包，還原前先依站台流程確認。', scene: 'data', admin: true,
  ),
  (
    id: 'adminkeys', group: '管理後台', title: '檢視金鑰輪替與憑證狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 金鑰輪替／網站憑證', app: '更多 → 帳號與偏好 → 管理後台 → 金鑰輪替／網站憑證',
    steps: [
      '進入金鑰管理區查看輪替狀態',
      '切到憑證區查看部署狀態',
      '核對到期日及站台既有維運計畫',
    ],
    result: '只讀取狀態，避免把任何秘密值複製到教學或截圖。', scene: 'security', admin: true,
  ),
];
