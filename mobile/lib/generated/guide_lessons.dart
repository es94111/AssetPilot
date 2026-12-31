// 由 tools/generate-app-content.mjs 產生，不要手改。
typedef GuideLessonData = ({
  String id, String group, String title, String path, String web, String app,
  List<String> steps, String result, String scene, bool admin,
});

const guideLessons = <GuideLessonData>[
  (
    id: 'home', group: '入門與首頁', title: '看懂首頁',
    path: '/dashboard', web: '首頁', app: '首頁',
    steps: [
      '看這個月還能花多少，或結餘多少',
      '往下看接下來 7 天要付的錢，和等你處理的事',
      '點「去確認」這類的連結，直接處理',
    ],
    result: '數字看起來怪怪的話，先看左上角是不是選對帳本。', scene: 'home', admin: false,
  ),
  (
    id: 'customhome', group: '入門與首頁', title: '把首頁排成自己要的樣子',
    path: '/dashboard', web: '首頁 → 編輯首頁', app: '首頁 → 編輯首頁',
    steps: [
      '按「編輯首頁」',
      '打開要看的，拖曳或按箭頭排順序',
      '回首頁看看，就是剛才排的樣子',
    ],
    result: '改了馬上生效，手機 App 和網頁會一起變。一起記帳的人看到的首頁不受影響。', scene: 'home', admin: false,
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
    path: '/finance/accounts', web: '帳戶 → 新增帳戶', app: '更多 → 帳戶 → 右上角的＋',
    steps: [
      '取個名字，選類型和幣別',
      '填「期初餘額」：開始記帳那天，裡面有多少錢',
      '存好後，看總資產對不對',
    ],
    result: '銀行、悠遊卡、錢包裡的現金，各開一個帳戶。記帳時就能選是用哪一個付的。', scene: 'settings', admin: false,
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
      '打開「記一筆」',
      '沒有網路也照樣記，會先存在這台裝置',
      '連上網路後，看這一筆送出了沒',
    ],
    result: '網頁連上網路會自己送出，App 要按「送出」。不確定有沒有記到的話，先找原本那一筆，不要馬上再記一次。', scene: 'notice', admin: false,
  ),
  (
    id: 'drafts', group: '記帳與帳戶', title: '沒網路時記的帳在哪裡',
    path: '/finance/transactions', web: '畫面下方的提示 → 看是哪幾筆', app: '更多 → 離線草稿',
    steps: [
      '看到「還沒入帳」，或網頁寫「還沒送出的交易」，就點進去',
      '看內容對不對，可以先改',
      '連上網路後送出',
    ],
    result: '網頁連上網路會自己送出。App 的草稿要你按「送出」才會記。沒有草稿時不會出現這一項。', scene: 'notice', admin: false,
  ),
  (
    id: 'categories', group: '記帳與帳戶', title: '新增和整理分類',
    path: '/finance/categories', web: '設定 → 分類', app: '更多 → 分類',
    steps: [
      '選收入或支出',
      '按「新增分類」，選要放在哪一個分類底下',
      '回到「記一筆」，新的分類就選得到了',
    ],
    result: '刪除用過的分類時，可以選要把那些交易移到哪裡。', scene: 'settings', admin: false,
  ),
  (
    id: 'tags', group: '記帳與帳戶', title: '用標籤把同一件事放在一起',
    path: '/finance/tags', web: '設定 → 標籤', app: '更多 → 標籤',
    steps: [
      '新增一個標籤，例如「旅行」',
      '打開一筆交易，按「加標籤」',
      '回到「交易」，只看貼了「旅行」的',
    ],
    result: '一筆帳只能有一個分類，但可以貼很多個標籤。機票、旅館和餐費貼同一個，就能一起看。', scene: 'settings', admin: false,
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
      '按左右的箭頭，換到想看的月份',
      '點一天，看那天的收支',
      '交易、固定收支和股利都在這裡，看有沒有漏掉',
    ],
    result: '顏色越深，那天花得越多。覺得少了哪一筆，先看左上角是不是選對帳本。', scene: 'calendar', admin: false,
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
    id: 'items', group: '交易明細與對帳', title: '同一張發票，分成不同分類',
    path: '/finance/invoices', web: '交易 → 發票 → 付款與品項分類', app: '更多 → 發票 → 付款與品項分類',
    steps: [
      '點一張發票，打開「付款與品項分類」',
      '在每一項下面選分類',
      '按「存好修改」',
    ],
    result: '沒有改的品項，分類和那筆交易一樣。整張用禮券付清的，也可以在這裡標記。', scene: 'invoice', admin: false,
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
    id: 'invest', group: '投資', title: '看持股現在值多少',
    path: '/stocks/portfolio', web: '投資 → 持股', app: '更多 → 投資 → 持股',
    steps: [
      '看總市值，和每一檔現在值多少',
      '點一檔，核對股數、平均成本和現價',
      '看走勢，現在比你的成本高還是低',
    ],
    result: '市值和帳面損益用現價估算，還沒賣掉以前都會變。', scene: 'invest', admin: false,
  ),
  (
    id: 'investtrades', group: '投資', title: '記錄一筆買進或賣出',
    path: '/stocks/transactions', web: '投資 → 交易', app: '更多 → 投資 → 交易',
    steps: [
      '選哪一檔、買進還是賣出、哪一天',
      '填股數、每股價格，和從哪個帳戶付',
      '看手續費和要付多少，對了就存好',
    ],
    result: '手續費和稅會自動算，和對帳單不一樣時可以自己改。美股可以填小數的股數。', scene: 'invest', admin: false,
  ),
  (
    id: 'dividends', group: '投資', title: '核對股利與實際入帳',
    path: '/stocks/dividends', web: '投資 → 股利', app: '更多 → 投資 → 股利',
    steps: [
      '看今年已經領了多少，是哪幾個月領的',
      '點一筆，核對入帳的日期和金額',
      '到「帳戶」看，那筆錢有沒有進去',
    ],
    result: '填實際入帳的那一天和金額。公司公告的日期，和錢真的進來的日期常常不一樣。', scene: 'invest', admin: false,
  ),
  (
    id: 'realized', group: '投資', title: '查看賣出後的損益',
    path: '/stocks/realized', web: '投資 → 損益', app: '更多 → 投資 → 損益',
    steps: [
      '看賣掉的股票一共賺或賠多少',
      '切到「每一筆」，找要看的那一次賣出',
      '賣出的錢，扣掉成本、手續費和稅，就是損益',
    ],
    result: '先買的先賣，成本也照這個順序算。', scene: 'invest', admin: false,
  ),
  (
    id: 'performance', group: '投資', title: '看這段期間賺了還是賠了',
    path: '/stocks/performance', web: '投資 → 績效', app: '更多 → 投資 → 績效',
    steps: [
      '選要看的期間，例如「今年」',
      '看市值和投入的錢，兩條線的差距就是賺賠',
      '線突然往上跳，到「交易」看是不是那天有買',
    ],
    result: '市值變高不一定是賺，也可能只是你又買了。', scene: 'invest', admin: false,
  ),
  (
    id: 'dca', group: '投資', title: '設定定期定額',
    path: '/stocks/settings', web: '投資 → 定期定額', app: '更多 → 投資 → 定期定額',
    steps: [
      '按「新增定期定額」',
      '選股票、每次扣多少、每個月哪一天買',
      '存好後，看下一次是哪一天',
    ],
    result: '遇到休市會順延。買到的股數和價格，到「交易」核對一次。', scene: 'invest', admin: false,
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
    id: 'loan', group: '預算與規劃', title: '算貸款每個月還多少',
    path: '/finance/goals', web: '規劃 → 目標與貸款 → 貸款', app: '更多 → 目標與貸款 → 貸款',
    steps: [
      '按「新增貸款」',
      '照合約填借多少、年利率和分幾期還',
      '看還款表：每一期還多少本金、多少利息',
    ],
    result: '這是照數字推算的，實際要繳多少以銀行為準。', scene: 'goal', admin: false,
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
    id: 'report', group: '報表與分析', title: '看錢花到哪裡去了',
    path: '/finance/reports', web: '分析 → 報表', app: '更多 → 報表',
    steps: [
      '期間選「本月」',
      '看哪一類花最多',
      '點那一類，看是哪幾筆',
    ],
    result: '上面會寫比前一段期間多花還是少花。', scene: 'report', admin: false,
  ),
  (
    id: 'heatmap', group: '報表與分析', title: '用收支熱力圖找花費高的日子',
    path: '/finance/reports', web: '分析 → 報表 → 熱力圖', app: '更多 → 熱力圖',
    steps: [
      '切到「熱力圖」，一格是一天',
      '在「顯示範圍」選最近一年，或某一年',
      '點一格看花了多少，按「看這天」看是哪幾筆',
    ],
    result: '顏色只用來比較多少，要看準確的金額就點那一天。', scene: 'calendar', admin: false,
  ),
  (
    id: 'yearly', group: '報表與分析', title: '用年度月表比較各月收支',
    path: '/finance/info-board', web: '分析 → 年度月表', app: '更多 → 年度月表',
    steps: [
      '看今年到現在存下多少',
      '點一個月，看那個月的收入、支出和結餘',
      '往下看「每月收支」，找出哪一項突然變多',
    ],
    result: '這一頁只看你的個人帳本，換到共用帳本也不會變。', scene: 'report', admin: false,
  ),
  (
    id: 'settings', group: '帳號、偏好與協作', title: '換深色模式、隱藏金額',
    path: '/settings', web: '設定 → 總覽', app: '更多 → 帳號與偏好',
    steps: [
      '在「外觀」選淺色、深色或跟隨系統',
      '選股票漲了用紅色還是綠色',
      '按最上面的眼睛，把金額都藏起來',
    ],
    result: '只影響這台裝置。再按一次眼睛，金額就會回來。', scene: 'settings', admin: false,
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
      '按「邀請成員」，填對方的信箱，再用 LINE 說一聲',
      '不用等對方加入，現在就能開始記',
    ],
    result: '新帳本會先放好常用分類和「現金」帳戶。對方用那個信箱登入就看得到邀請，沒點信也沒關係。', scene: 'people', admin: false,
  ),
  (
    id: 'roles', group: '帳號、偏好與協作', title: '改成員權限、再提醒或收回邀請',
    path: '/settings/ledgers', web: '設定 → 帳本與成員 → 成員', app: '更多 → 切換帳本 → 成員',
    steps: [
      '在「我的帳本」點那一本',
      '點一位成員，改成「可編輯」或「只能看」',
      '在「等對方加入」按「再提醒」，或按「收回」取消邀請',
    ],
    result: '只有擁有者能改。擁有者要離開，要先把帳本交給別人。', scene: 'people', admin: false,
  ),
  (
    id: 'notifications', group: '帳號、偏好與協作', title: '定期把報表寄到信箱',
    path: '/settings/notifications', web: '設定 → 通知 → 定期寄送報表', app: '更多 → 帳號與偏好 → 定期寄送報表',
    steps: [
      '按「新增寄送」。App 第一次用時，直接點想要多久寄一次',
      '選每天、每週或每個月，和幾點寄',
      '存好後，清單上看得到什麼時候寄',
    ],
    result: '這個網站要先設定好寄信，報表才寄得出去。', scene: 'notice', admin: false,
  ),
  (
    id: 'phone', group: '帳號、偏好與協作', title: '讓手機跳出帳單和預算通知',
    path: '/settings/notifications', web: '設定 → 通知', app: '更多 → 帳號與偏好 → 手機通知',
    steps: [
      '在要收通知的那支手機，打開上面寫的那一頁',
      'App 打開「在這支手機通知我」，網頁按「打開通知」',
      '手機再問一次時，按「允許」',
    ],
    result: '沒有跳出來問的話，到手機的設定裡，把 AssetPilot 的通知打開。', scene: 'notice', admin: false,
  ),
  (
    id: 'widget', group: '帳號、偏好與協作', title: '把 iPhone 小工具的金額藏起來',
    path: '', web: '這項設定在 iPhone App', app: '更多 → 帳號與偏好 → 桌面小工具隱藏金額',
    steps: [
      '先把 AssetPilot 小工具放到 iPhone 主畫面',
      '打開「桌面小工具隱藏金額」',
      '回到主畫面，金額變成圓點',
    ],
    result: '和 App 裡的隱藏金額分開設定，兩邊互不影響。', scene: 'settings', admin: false,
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
    id: 'export', group: '匯入匯出與整合', title: '把交易下載成試算表',
    path: '/settings/export', web: '設定 → 匯入匯出', app: '更多 → 匯入匯出',
    steps: [
      '選 CSV 或 Excel',
      '按要的那一種，例如「交易記錄」右邊的按鈕',
      '打開看看對不對，再收到安全的地方',
    ],
    result: '檔案裡是真正的金額，隱藏金額時也一樣。想留一份完整的備份，用同一頁的「備份我的資料」。', scene: 'data', admin: false,
  ),
  (
    id: 'ai', group: '匯入匯出與整合', title: '讓 ChatGPT、Claude 看你的帳本',
    path: '/settings/mcp', web: '設定 → AI 工具', app: '更多 → AI 工具',
    steps: [
      '複製連線位址，貼到 ChatGPT 或 Claude',
      '看清楚是哪個工具，再按「允許連接」',
      '回到「AI 工具」，看它能做什麼',
    ],
    result: '一開始只能看，不能改。要讓它幫你記帳，再自己打開。不用了就按「中斷」。', scene: 'tool', admin: false,
  ),
  (
    id: 'api', group: '匯入匯出與整合', title: '用自己的程式記帳（API 與 Webhook）',
    path: '/settings/api-integration', web: '設定 → API 與 Webhook', app: '更多 → API 與 Webhook',
    steps: [
      '按「新增權杖」，取個名字，只選需要的權限',
      '新增 Webhook，選什麼事情發生時要通知',
      '回到清單，看有沒有正常送到',
    ],
    result: '權杖就像密碼，不要貼到別的地方。不用了就撤銷。', scene: 'tool', admin: false,
  ),
  (
    id: 'pwa', group: '匯入匯出與整合', title: '把網頁加入手機主畫面',
    path: '/more', web: '手機瀏覽器選單 → 加入主畫面或安裝', app: '直接開啟 iOS／Android App',
    steps: [
      '用手機瀏覽器打開這個網站',
      '在瀏覽器的分享或選單裡，選「加入主畫面」',
      '以後從主畫面的圖示打開',
    ],
    result: '這樣打開的還是網頁版。桌面小工具這些功能，要裝 App 才有。', scene: 'tool', admin: false,
  ),
  (
    id: 'about', group: '匯入匯出與整合', title: '查版本、隱私與資料來源',
    path: '/api-credits', web: '更多 → 版本資訊', app: '更多 → 版本資訊',
    steps: [
      '點「版本資訊」，看現在是哪一版、最近改了什麼',
      '點「資料來源與授權」，看股價和匯率從哪裡來',
      '點「隱私權政策」，看我們存了什麼',
    ],
    result: '回報問題時，附上版本和手機型號，截圖先遮住金額和帳本名稱。', scene: 'tool', admin: false,
  ),
  (
    id: 'adminusers', group: '管理後台', title: '管理使用者與註冊條件',
    path: '/settings/admin', web: '設定 → 管理後台 → 使用者與權限／註冊與登入', app: '更多 → 帳號與偏好 → 管理後台 → 使用者與權限／註冊與登入',
    steps: [
      '看有哪些人、誰是管理員',
      '到「註冊與登入」，看現在誰可以註冊',
      '拿幾個信箱對一對，該進來的進得來就好',
    ],
    result: '有填名單時以名單為準，「開放註冊」的開關不會用到。', scene: 'people', admin: true,
  ),
  (
    id: 'adminlog', group: '管理後台', title: '查登入紀錄和操作紀錄',
    path: '/settings/admin', web: '設定 → 管理後台 → 登入紀錄／操作紀錄', app: '更多 → 帳號與偏好 → 管理後台 → 登入紀錄／操作紀錄',
    steps: [
      '選從哪一天到哪一天。手機要先按「篩選」',
      '結果選「只看失敗」，手機再按「看結果」',
      '點一筆，看是誰、從哪裡登入、為什麼失敗',
    ],
    result: '裡面有別人的信箱和網路位址，不要截圖傳出去。「操作紀錄」也是這樣找。', scene: 'security', admin: true,
  ),
  (
    id: 'adminstocks', group: '管理後台', title: '檢視股價更新狀態',
    path: '/settings/admin', web: '設定 → 管理後台 → 股價更新', app: '更多 → 帳號與偏好 → 管理後台 → 股價更新',
    steps: [
      '看「自動更新股價」有沒有打開',
      '看多久更新一次，上次是什麼時候',
      '有幾檔沒抓到的話，按「現在更新」再試一次',
    ],
    result: '沒抓到的會維持之前的價格。台股只在開盤時自動更新，晚上和假日不會動。', scene: 'invest', admin: true,
  ),
  (
    id: 'adminfiles', group: '管理後台', title: '查看照片和時區設定',
    path: '/settings/admin', web: '設定 → 管理後台 → 照片／伺服器時間', app: '更多 → 帳號與偏好 → 管理後台 → 照片／伺服器時間',
    steps: [
      '看新照片放在哪裡、一張最大多少',
      '到「伺服器時間」，看時鐘準不準、是哪個時區',
      '到「報表寄送」核對：時間照收件人的時區，不是主機的',
    ],
    result: '時鐘差太多，登入和 Passkey 可能會失敗。', scene: 'settings', admin: true,
  ),
  (
    id: 'adminemail', group: '管理後台', title: '檢查寄信和推播能不能用',
    path: '/settings/admin', web: '設定 → 管理後台 → 寄信／推播', app: '更多 → 帳號與偏好 → 管理後台 → 寄信／推播',
    steps: [
      '看「主要」和「備援」有沒有設定好',
      '到「推播」，看金鑰有沒有設定',
      '按「寄一封測試信給我」，看有沒有收到',
    ],
    result: '沒有設定寄信的話，報表和帳本邀請都寄不出去。', scene: 'notice', admin: true,
  ),
  (
    id: 'adminreports', group: '管理後台', title: '檢查定期報表有沒有寄出去',
    path: '/settings/admin', web: '設定 → 管理後台 → 報表寄送', app: '更多 → 帳號與偏好 → 管理後台 → 報表寄送',
    steps: [
      '看有哪幾份、什麼時候寄',
      '找有沒有寫著「上次沒有寄成功」的',
      '點進去看原因，修好後按「馬上寄」',
    ],
    result: '寄不出去時，先到「寄信」看寄信服務正不正常。', scene: 'report', admin: true,
  ),
  (
    id: 'adminai', group: '管理後台', title: '檢查通知辨識能不能用',
    path: '/settings/admin', web: '設定 → 管理後台 → 通知辨識', app: '更多 → 帳號與偏好 → 管理後台 → 通知辨識',
    steps: [
      '看「開放 iPhone 使用」有沒有打開',
      '看服務網址和 API 金鑰填好了沒',
      '按「測試連線」，會送一則假的消費通知試試看',
    ],
    result: '測試用的是假通知，不會送出任何人的消費紀錄。', scene: 'notice', admin: true,
  ),
  (
    id: 'adminbackup', group: '管理後台', title: '檢查備份，確定還原得回來',
    path: '/settings/admin', web: '設定 → 管理後台 → 備份', app: '更多 → 帳號與偏好 → 管理後台 → 備份',
    steps: [
      '看自動備份有沒有打開、多久一次',
      '看上次成功是什麼時候，最近一次有沒有成功',
      '定期拿最新一份，在測試用的主機還原看看',
    ],
    result: '還原會取代所有人的資料，不要在正式的網站上試。', scene: 'data', admin: true,
  ),
  (
    id: 'sitebackup', group: '管理後台', title: '備份和還原整個網站',
    path: '/settings/export', web: '設定 → 匯入匯出 → 備份整個網站', app: '更多 → 匯入匯出 → 備份整個網站',
    steps: [
      '用超級管理員登入，找到「備份整個網站」',
      '可以下載一份加密的備份，也可以用備份還原',
      '往下看「Restic 定期備份」有沒有打開',
    ],
    result: '還原會蓋掉所有人的資料，按下去以前先下載一份現在的。備份的密語要收好，忘記就打不開。', scene: 'data', admin: true,
  ),
  (
    id: 'adminkeys', group: '管理後台', title: '檢查金鑰和網站憑證',
    path: '/settings/admin', web: '設定 → 管理後台 → 金鑰輪替／網站憑證', app: '更多 → 帳號與偏好 → 管理後台 → 金鑰輪替／網站憑證',
    steps: [
      '看登入、API 金鑰和照片的金鑰多久換一次',
      '到「網站憑證」，看用到哪一天',
      '快到期前先準備好新的，貼上去換掉',
    ],
    result: '這兩頁只會寫日期和狀態，不會顯示金鑰的內容。', scene: 'security', admin: true,
  ),
];
