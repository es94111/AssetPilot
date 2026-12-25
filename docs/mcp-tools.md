# AssetPilot MCP 工具對照與操作手冊

先讓 AI 列出帳本，再指定一本查詢。剛連線就能看明細、彙整收支、查持股和試算卡費。要記帳或改備註，再到網頁為這個連線開啟對應權限。

```text
設定 → AI 工具 → 複製連線位址 → 在 AI 用戶端完成授權
                                   ↓
                            list_ledgers 選帳本
                                   ↓
                 帶 ledgerId 查帳戶、分類、交易或股票
                                   ↓
                  需要寫入時才開權限 → 寫入 → 查回核對
```

第一次連線可以用這段話試查。

> 請用 AssetPilot 列出我能查看的帳本和角色，先不要寫入。選定帳本後，分別查 2026 年 10 月的收入、支出和前三大支出分類，列出查詢起訖日與台幣金額。同名帳本先讓我選。

本手冊說明 v8.1.0 的 20 項遠端工具。更早的版本有 17 項，沒有標籤、儲蓄目標和還款計畫查詢。工具顯示的版號（`serverInfo.version`）和 AssetPilot 相同，更早的版本一律是 `1.0.0`。ChatGPT 等用戶端會記住連線當時的工具與版號，網站更新後請在用戶端重新整理這個連線。不同版本或授權可能看到不同清單，請用 [`tools/list`](#自行串接) 確認。[網頁功能對照](#網頁功能對照)可直接跳到每項工具的參數與範例。遇到連線或結果問題，請看[錯誤排除](#錯誤排除)。

## 連線與權限

1. 在 AssetPilot 的「設定 → AI 工具」（`/settings/mcp`）複製「連線位址」，格式是 `https://你的網域/api/mcp`。`/mcp` 是說明頁。
2. 在支援遠端 MCP 的 AI 用戶端新增連接器，貼上位址，選擇 OAuth。這會帶你回 AssetPilot 登入。確認帳號、工具名稱和「完成後回到」的網域，再按「允許連接」。
3. 回到 AI 用戶端試問「列出我的帳本和角色」。若要寫入，在「現在連了哪些」選該工具，打開「可以新增」或「可以改備註」。這兩個開關各自生效，變更後請重新取得工具清單。

4. 在「現在連了哪些」選取 OAuth 連線或個人憑證。在「可以用多久」選擇期限，並在「可用的查詢工具」勾選或取消工具，再按「儲存」。清空查詢清單不會關閉寫入開關。要停止所有操作請中斷連線或撤銷憑證。
5. 修改後請用戶端重新取得工具清單。停用的工具也無法直接呼叫。工具之間可能包含相同資料，例如彙總和交易明細。這些選項控制工具的使用，無法遮蔽其他工具回傳的個別欄位。
6. OAuth 授權期限是最晚可用時間，原有權杖仍依協定到期和換發。超過使用者設定的期限後，讀取、寫入和自動續期都會被拒絕。需要再次使用時，請重新連接並檢查權限。

下表假設已勾選全部查詢工具。

| 連線開關 | 此版本可見的工具 | 在目標帳本可做的事 |
| --- | --- | --- |
| 兩者都關 | 17 項唯讀工具 | 查詢和試算 |
| 只開「可以新增」`allowCreate` | 19 項 | 另可新增交易、建立信用卡還款紀錄 |
| 只開「可以改備註」`allowUpdateNote` | 18 項 | 另可覆寫或清空一筆交易的備註 |
| 兩者都開 | 20 項 | 以上全部。沒有刪除工具 |

**寫入要同時通過連線和帳本兩層檢查。** 只有擁有者 `owner`、編輯者 `editor` 能寫。檢視者 `viewer` 即使看到寫入工具，也只能讀。反過來，`readOnly: false` 只說明帳本角色，仍須有連線權限。權限開關適用於該連線能存取的帳本，無法把它限制在某一本。成員資格每次呼叫都會重新檢查。

- OAuth 唯一範圍是 `mcp:read`。即使開啟寫入也沿用這個範圍。同帳號、同一 OAuth 用戶端仍有有效授權時，再授權會沿用開關。原授權全部失效後重新連線，寫入預設關閉。
- 用戶端只支援手動貼憑證時，由本人在「進階：個人憑證 → 新增憑證」建立 MCP 個人存取憑證（PAT）。名稱 1–100 字，可設未來的到期時間，每個帳號最多 20 組有效憑證。明文只顯示一次，直接放進用戶端的憑證欄，勿貼進對話、網址或程式碼。每組 PAT 各有自己的開關。
- 停止存取時，回到同一頁選 OAuth「中斷」或個人憑證「撤銷」。一般登出不會撤銷 OAuth。中斷後已記的帳會保留，對方先前讀到的內容也無法收回。

## 網頁功能對照

| 網頁位置 | 想做的事 | 工具 | 權限 |
| --- | --- | --- | --- |
| 共用帳本 `/settings/ledgers` | 找帳本、確認角色 | [`list_ledgers`](#list_ledgers) | 唯讀 |
| 帳戶 `/finance/accounts` | 找帳戶 ID、幣別、期初餘額 | [`list_accounts`](#list_accounts) | 唯讀 |
| 分類 `/finance/categories` | 分辨父分類和子分類 | [`list_categories`](#list_categories) | 唯讀 |
| 交易 `/finance/transactions` | 找一筆交易、查備註 | [`list_transactions`](#list_transactions) | 唯讀 |
| 報表 `/finance/reports` | 查一段期間的收入或支出 | [`get_transactions_summary`](#get_transactions_summary) | 唯讀 |
| 預算 `/finance/budget` | 查每月額度和已用金額 | [`list_budgets`](#list_budgets) | 唯讀 |
| 固定收支 `/finance/recurring` | 查排程、辨識停用項目 | [`list_recurring`](#list_recurring) | 唯讀 |
| 交易 `/finance/transactions` | 記收入、支出或同幣別轉帳 | [`create_transaction`](#create_transaction) | 新增 |
| 交易詳情 `/finance/transactions` | 改一筆交易的備註 | [`update_transaction_note`](#update_transaction_note) | 改備註 |
| 帳戶 `/finance/accounts` | 試算各張信用卡的分配金額 | [`get_credit_card_repayment_preview`](#get_credit_card_repayment_preview) | 唯讀 |
| 帳戶 `/finance/accounts` | 按總金額記下還款 | [`create_credit_card_repayment`](#create_credit_card_repayment) | 新增 |
| 帳戶 `/finance/accounts` | 查還款摘要與異動 | [`list_credit_card_repayments`](#list_credit_card_repayments) | 唯讀 |
| 持股 `/stocks/portfolio` | 查庫存、估值、未實現損益 | [`list_stock_holdings`](#list_stock_holdings) | 唯讀 |
| 股票交易 `/stocks/transactions` | 查買賣、手續費、稅 | [`list_stock_transactions`](#list_stock_transactions) | 唯讀 |
| 股利 `/stocks/dividends` | 查現金股利、配股、再投資 | [`list_stock_dividends`](#list_stock_dividends) | 唯讀 |
| 定期定額 `/stocks/settings` | 查股票扣款排程 | [`list_stock_recurring`](#list_stock_recurring) | 唯讀 |
| 已實現損益 `/stocks/realized` | 查賣出明細與整段期間的損益 | [`get_stock_realized_pl`](#get_stock_realized_pl) | 唯讀 |
| 標籤 `/finance/tags` | 找標籤及使用次數 | [`list_tags`](#list_tags) | 唯讀 |
| 儲蓄目標 `/finance/goals` | 查進度、缺額及預計達成日 | [`list_goals`](#list_goals) | 唯讀 |
| 還款計畫 | 查月付金及剩餘本金 | [`list_repayment_plans`](#list_repayment_plans) | 唯讀 |

這三個查詢使用既有的讀取授權。升級後，仍有效的遠端連線也能查詢這些資料。若不希望某個工具看到，請先在「設定 → AI 工具」中斷或撤銷該連線。

**需要更完整的操作時**，可用[公開 API 或本機 MCP](ledger-api.md)維護預算、目標、固定收支、標籤、交易、信用卡還款、對帳、發票和投資等。照片上傳下載、收據辨識、檔案匯出、發票連線設定及 Webhook 管理請用公開 API。成員管理、備份和登入安全設定仍須在網頁操作。

## 範例讀法

以下 JSON 是 `tools/call` 裡的 `params.arguments`。`shared`、`h-bank` 等是[測試帳本](../server/internal/mcpserver/story_test.go)的示意 ID，實際操作請換成同一本帳本查到的值。**寫入範例會改變帳本**，請先確認內容，每次新操作另產生一個防重複鍵。

- **選帳本**　除 `list_ledgers` 外都接受選填字串 `ledgerId`。省略或留白會用個人帳本，網頁上次選的共用帳本不會自動帶入。跨工具要重複傳同一個 `ledgerId`。
- **分頁**　標示「分頁」的工具接受正整數 `page`（預設 1）和 `pageSize`（預設 20，最多 200）。讀 `items` 與 `total`、`page`、`pageSize`、`totalPages`。若 `page < totalPages`，保留條件，把 `page` 加 1 繼續查。查不到資料時 `totalPages` 可以是 0。
- **日期**　用 `YYYY-MM-DD`，包含起訖日。明細用 `dateFrom`、`dateTo`，沒填的一端不限。收支彙總另用 `from`、`to`。清單多以文字比對日期，請補齊月份和日期的前導零。
- **型別**　除特別標示外，參數是字串。選填欄位不用就省略，勿傳 `null`。未宣告的參數會被忽略，拼錯的篩選條件可能讓範圍變大。例如把 `ledgerId` 打成 `ledgerID` 就可能誤用個人帳本。
- **防止重複入帳**　`create_transaction` 和 `create_credit_card_repayment` 都接受 `idempotencyKey`。每次新操作給一個不同的非空字串。同一憑證、同一帳本、同一鍵在 24 小時內重送，會回傳第一次成功的結果。兩個新增工具共用這組鍵，也不靠金額區分。請用不同前綴，僅在重試相同操作時沿用原鍵。換憑證、重新授權取得另一組權杖或逾期後，請先查紀錄再決定是否重送。JSON-RPC 的 `id` 只用來配對回應。

## 帳本、收支與預算

### list_ledgers

**唯讀，無參數、不分頁。** 列出個人帳本及已加入的共用帳本。從 `items` 讀取 `name`、`ledgerId`、`role`、`isShared` 和 `readOnly`。尚未接受的邀請不在清單內。選定後記住 `ledgerId`，不要用名稱代替。

```json
{}
```

### list_accounts

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。找出記帳或還款用的 `id`，搭配 `name`、`category`、`accountType`、`currency` 和 `excludeFromTotal` 確認帳戶。

```json
{"ledgerId":"shared","page":1,"pageSize":50}
```

`initialBalance` 是期初餘額。這份清單沒有目前餘額、停用狀態或信用卡綁定的扣款帳戶。查目前餘額請開「帳戶」，核對可還款的卡片則用[還款試算](#get_credit_card_repayment_preview)。

### list_categories

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。回傳 `id`、`name`、`type`、`color` 和 `parentId`。找出支出分類「餐飲 → 午餐」時，先找父層，再選 `type` 為 `expense` 且 `parentId` 等於該父層 ID 的「午餐」。查完所有頁再判斷是否缺分類。

```json
{"ledgerId":"shared","page":1,"pageSize":200}
```

### list_tags

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。查看 `id`、`name`、`color`、`isActive` 與 `usageCount`。先篩選啟用中的標籤，再核對使用次數。

```json
{"ledgerId":"shared","page":1,"pageSize":50}
```

### list_goals

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。用 `targetAmount`、`contributedAmount`、`remainingAmount` 和 `daysRemaining` 檢查每個儲蓄目標的進度，金額以新台幣計。剩餘天數依所選帳本的時區計算。

```json
{"ledgerId":"shared","pageSize":10}
```

### list_repayment_plans

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。先看 `scheduleValid`，再用 `monthlyPayment` 與 `remainingBalance` 核對月付金及估算的剩餘本金。實際信用卡還款紀錄另查 [`list_credit_card_repayments`](#list_credit_card_repayments)。

```json
{"page":1,"pageSize":20}
```

### list_transactions

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`、`dateFrom`、`dateTo`、`type`、`categoryId`、`accountId`、`keyword`、`excludeTransfer`。依日期由新到舊回傳交易 `id`、`type`、`amount`、`currency`、`date`、分類及帳戶的 ID 和名稱、`note`。

```json
{"ledgerId":"shared","dateFrom":"2026-10-01","dateTo":"2026-10-31","type":"expense","accountId":"h-bank","categoryId":"h-lunch","keyword":"coffee","excludeTransfer":true,"page":1,"pageSize":20}
```

- `type` 可填 `income`、`expense`、`transfer_in` 或 `transfer_out`。`excludeTransfer` 是布林值，預設不排除轉帳。查轉入或轉出時不要同時傳 `true`。
- `keyword` 只比對備註，忽略大小寫，`%` 和 `_` 有萬用字元效果。`categoryId` 只比對該 ID，不會自動涵蓋子分類。這裡不能用金額或交易 ID 直接篩選，請縮小日期和帳戶範圍後比對 `items`。
- **外幣要先確認單位。** 此版回傳資料庫的台幣入帳金額 `amount`，`currency` 仍可能是外幣，不含原幣金額和匯率。例如新增 10 美元、匯率 32，新增結果是 `10`，查明細可見 `amount: 320`、`currency: "USD"`。不要再乘一次匯率。明細也包含「不列入統計」的項目，查報表總額請用下項工具。

### get_transactions_summary

**唯讀，不分頁。** 選填 `ledgerId`、`type`（`expense` 或 `income`）、`from`、`to`。預設查帳本資料擁有者時區的本月支出，從月初到月底。只給 `from` 時查到今天，只給 `to` 時從該月 1 日開始。查結餘時對同一區間分別查一次收入和支出，再用收入減去支出。

```json
{"ledgerId":"shared","type":"expense","from":"2026-10-01","to":"2026-10-31"}
```

先確認 `periodStart`、`periodEnd`，再看台幣 `total`。`catMap` 按名稱彙總，`categoryBreakdown` 保留分類階層，`dailyMap`、`monthlyMap` 分別按日、月彙總。不計轉帳和「不列入統計」的交易。支出可按已綁定的發票品項拆分分類，日、月和總額仍按交易計算。沒有帳戶或分類篩選參數。

### list_budgets

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`、`yearMonth`（`YYYY-MM`，不填查所有月份）。每筆有 `id`、`categoryId`、`yearMonth`、`amount` 和 `used`。剩餘預算是 `amount - used`，負數表示超支。

```json
{"ledgerId":"shared","yearMonth":"2026-11","page":1,"pageSize":20}
```

`used` 計入該月符合統計條件的台幣支出，含國外刷卡手續費。父分類預算涵蓋子分類，整體預算與各分類也可能重疊，請分別比較。這裡只查已有設定的預算。

### list_recurring

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。查固定收支設定，回傳 `id`、`type`、`amount`、`currency`、`categoryId`、`accountId`、`frequency`、`startDate`、`note` 和 `isActive`。金額為台幣入帳值，`currency` 可能是原幣。先按 `isActive` 分出啟用的排程，實際入帳情形另查交易明細。

```json
{"ledgerId":"shared","page":1,"pageSize":20}
```

## 記帳和更正

> 請先在共用帳本找出銀行帳戶和「午餐」子分類，核對 10 月 15 日有沒有同一筆 120 元的午餐。列出預計使用的帳本、帳戶、分類和日期，等我確認後再新增一次，最後回報交易 ID。

### create_transaction

**需「可以新增」及帳本寫入權。** 先查帳戶與分類。新交易一律要傳 `type`、`amount`，即使舊版（v8.0.1）的 `inputSchema` 沒將這兩欄列為必填。

| 欄位 | 何時要填 | 規則 |
| --- | --- | --- |
| `type`、`amount` | 必填 | `income`、`expense` 或 `transfer`。金額為大於 0 的有限數字或數字字串，支出也填正數 |
| `ledgerId`、`date`、`note`、`idempotencyKey` | 選填 | 未指定日期用帳本時區的今天。轉帳未填備註時使用「轉帳」。建議每次都帶防重複鍵 |
| `accountId` | 收入、支出 | 帳本剛好只有一個帳戶可省略。多個時必填，沒有帳戶須先在網頁建立。已停用的信用卡不能新增支出 |
| `categoryId` | 收入、支出選填 | 用同帳本、對應收支類型的子分類 ID。父分類會報錯，查無該 ID 時仍可能成功並歸為未分類 |
| `currency`、`fxRate` | 收入、支出選填 | 幣別預設 `TWD`，外幣請明填。匯率填數字，代表一單位外幣折合多少台幣，必須大於 0。台幣採 1 |
| `fromAccountId`、`toAccountId` | 轉帳必填 | 兩個不同的同帳本、同幣別帳戶。金額按帳戶幣別，轉帳忽略 `currency`、`fxRate`、`categoryId` 和 `accountId` |

**記支出。** 收入改用 `income` 與收入子分類。成功後核對回傳的 `id`、原幣 `amount`、`currency`、`date`、`categoryId`、`accountId`、`note` 和 `createdAt`。

```json
{"ledgerId":"shared","type":"expense","amount":120,"currency":"TWD","date":"2026-10-15","accountId":"h-bank","categoryId":"h-lunch","note":"午餐","idempotencyKey":"txn-20261015-lunch-01"}
```

**記外幣收入。** 下例把 10 美元按示意匯率 32 入帳，省略分類。新增時核對原幣 10 美元，再用 `list_transactions` 依同日、同帳戶和回傳 ID 核對台幣 320 元。

```json
{"ledgerId":"shared","type":"income","amount":10,"currency":"USD","fxRate":32,"date":"2026-10-15","accountId":"h-usd","note":"利息","idempotencyKey":"txn-20261015-interest-01"}
```

外幣省略匯率會依序採用帳本設定、內建值，兩者都缺時可能用 1。格式不符三個英文字母的幣別可能被當成台幣。請先核對幣別與實際匯率。符合國外刷卡手續費條件時，系統另建一筆支出。

**記同幣別轉帳。** 例如從銀行轉到一張指定的台幣信用卡。成功會回傳 `transferOut` 和 `transferIn`，各有自己的 `id` 並以 `linkedId` 互相連結。兩筆都是轉帳，不再記一筆支出。同一筆卡費若已用總額還款工具登記，就不要再轉一次。

```json
{"ledgerId":"shared","type":"transfer","amount":"500","date":"2026-10-16","fromAccountId":"h-bank","toAccountId":"h-card1","note":"指定卡片繳費","idempotencyKey":"txn-20261016-card1-01"}
```

### update_transaction_note

**需「可以改備註」及帳本寫入權。** 必填 `transactionId`、`note`，選填 `ledgerId`。先用 `list_transactions` 比對日期、帳戶、金額和原備註，將該筆 `id` 填入 `transactionId`。這會覆寫整段文字。要追加請先保留原文，傳空字串 `""` 會清空。

```json
{"ledgerId":"shared","transactionId":"h-tx01","note":"午餐，已核對收據"}
```

上限為 200 個 UTF-16 單位，部分表情符號占兩個。不能改其他欄位或自動產生的國外刷卡手續費。轉出、轉入各有自己的備註，改一邊不會連動另一邊。成功後核對 `ok` 和 `transaction.note`。

網頁交易詳情的「還原 AI 改的備註」只保留前一次內容，請勿盲目重送。若要移除 AI 新增的交易，請在網頁核對「移除 AI 記的這筆」連帶影響的轉帳或手續費。

有設定 Webhook（事件通知）時，新增收入或支出會送出 `transaction.created`，改備註會送出 `transaction.updated`。一般轉帳與命中防重複鍵的重送不會觸發新增事件。

## 信用卡還款

> 先用指定銀行帳戶試算 3,000 元怎麼分給各張卡。列出每張卡的幣別、分配金額、預估餘額和有沒有溢繳，先不要建立紀錄。

### get_credit_card_repayment_preview

**唯讀，不分頁，不入帳。** 必填 `fromAccountId`、`totalAmount`，選填 `ledgerId`。從 `list_accounts` 找銀行帳戶 ID。總金額按付款帳戶幣別填正整數，可傳數字或數字字串，至少等於可還款的卡片張數。

```json
{"ledgerId":"shared","fromAccountId":"h-bank","totalAmount":3000}
```

只分配給綁定這個銀行帳戶且目前有欠款的卡，依各卡欠款比例分配。先核對 `currency`、`totalAmount`、`totalDebt`、`cardCount`、`isOverpay` 和 `overpayAmount`。若有溢繳，先確認是否符合原意。`allocations` 內每張卡的 `amount` 是付款帳戶幣別，`amountInCardCurrency` 和 `balanceAfter` 則按 `cardCurrency` 顯示。負餘額代表仍有欠款。

### create_credit_card_repayment

**需「可以新增」及帳本寫入權。** 必填 `fromAccountId` 和 `totalAmount`，規則同試算。選填 `ledgerId`、`date`、`idempotencyKey`。日期預設帳本時區的今天。此工具只記錄帳本內的轉帳和還款摘要，不會向銀行發出付款指令。

```json
{"ledgerId":"shared","fromAccountId":"h-bank","totalAmount":3000,"date":"2026-10-20","idempotencyKey":"repay-20261020-bank-01"}
```

送出時會依當下欠款重新分配，試算不會鎖定結果，`date` 也不會把欠款還原到歷史日期。不能指定逐卡金額，超額也可能入帳。每張卡各產生一組轉出與轉入。成功後保存 `summaryId`，核對 `ok`、`date`、`fromAccountId`、`currency`、`totalAmount` 和 `allocations`。

### list_credit_card_repayments

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`、`dateFrom`、`dateTo`。按還款日期查摘要。比對 `items[].id` 與建立時的 `summaryId`，再核對當時的 `fromAccount`、`totalAmount`、`inputMode`、`date` 和 `allocations`。單獨建立的一般轉帳不會產生這份摘要。

```json
{"ledgerId":"shared","dateFrom":"2026-10-20","dateTo":"2026-10-20","page":1,"pageSize":20}
```

`stale: true` 表示摘要與現有交易不符。查看 `allocations[].status` 找出完整（`intact`）、已修改（`modified`）或已刪除（`deleted`）的那組轉帳，回網頁核對後再處理，避免重記。

## 股票與股利

> 請查這本帳的持股，按幣別分組並標出缺價的股票。再查 2026 年賣出的已實現損益，以台幣彙總。請分開列出持有中和已賣出的結果。

### list_stock_holdings

**唯讀，不分頁。** 只接受選填 `ledgerId`。查目前仍持有的股票，從 `holdings` 讀取 `stockId`、`symbol`、`name`、`currency`、`shares`、`avgCost`、`currentPrice`、`marketValue`、`unrealizedPL` 和 `priced`。讀取帳本已保存的價格，不會更新行情。

```json
{"ledgerId":"shared"}
```

- `priced: false` 時市值與未實現損益顯示 0，代表缺價。即使 `health.available` 為真，仍要比較 `health.pricedHoldingCount` 與 `health.holdingCount`，避免漏掉部分持股。
- `health.unavailableReason` 可能是 `noHoldings`、`missingPrices` 或 `mixedCurrencies`。跨幣別時頂層 `marketValue` 未做統一換匯，請按每筆的幣別分組。
- 其他股票工具的 `stockId` 是帳本內部 ID。先用 `symbol` 和名稱核對。已全數賣出時，從下一項交易紀錄找回 ID。

### list_stock_transactions

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`、`stockId`、`dateFrom`、`dateTo` 和 `type`（`buy`、`sell`）。依交易日查買賣。查單一標的要傳 `stockId`，直接傳 `symbol` 會被忽略。

```json
{"ledgerId":"shared","stockId":"h-s1","type":"sell","dateFrom":"2026-01-01","dateTo":"2026-12-31","page":1,"pageSize":20}
```

每筆有交易 `id`、標的、市場 `market`、幣別、交易日、股數 `shares`、成交價 `price`、手續費 `fee`、交易稅 `tax`、當沖標記 `dayTrade` 和備註。買賣成本與已實現損益請用下方損益工具核對。

### list_stock_dividends

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`、`stockId`、`dateFrom`、`dateTo`。依股利紀錄的日期查已登記的發放資料，查不到尚未登記的未來配息。

```json
{"ledgerId":"shared","stockId":"h-s2","dateFrom":"2026-08-01","dateTo":"2026-08-31","page":1,"pageSize":20}
```

核對 `currency`、現金股利 `cashDividend`、配股股數 `stockDividendShares` 和再投資標記 `reinvest`。`reinvestShares`、`reinvestPrice` 是再投資股數和價格，勿把股數當現金相加。

### list_stock_recurring

**唯讀，分頁。** 選填 `ledgerId`、`page`、`pageSize`。回傳定期定額的 `id`、`stockId`、市場、代號、幣別、`amount`、`frequency`、`startDate`、`isActive` 和備註。要找特定股票或啟用中的排程，請讀完各頁再篩選。實際買入股數與價格要查股票交易。

```json
{"ledgerId":"shared","page":1,"pageSize":50}
```

### get_stock_realized_pl

**唯讀，明細分頁。** 選填 `ledgerId`、`page`、`pageSize`、`stockId`、`dateFrom`、`dateTo`。日期篩選賣出日，計算成本時仍會納入區間以前的買進，按先進先出計算。下例只查一檔，刪去 `stockId` 即可查全部。

```json
{"ledgerId":"shared","stockId":"h-s1","dateFrom":"2026-01-01","dateTo":"2026-12-31","page":1,"pageSize":20}
```

`items` 包含 `transactionId`、`sellDate`、`totalCost`、`feeAndTax`、`realizedPL`、`realizedPLTwd` 和 `returnRate` 等欄位。`summary` 涵蓋整個篩選結果，翻頁時不要重複累加。跨市場可讀 `summary.totalRealizedPLTwd`、`summary.overallReturnRateTwd`。台幣欄位依查詢時可用的匯率換算，未逐筆套用賣出日匯率。沒有正成本時整體報酬率為 `null`。

## 自行串接

使用現成連接器可以跳過本節。自行開發時，先用唯讀連線完成 `initialize`、`tools/list`、`list_ledgers`，確認能正確解析結果再加寫入流程。

### OAuth 端點與時效

正式環境的 `APP_URL` 要設為對外 HTTPS 來源，例如 `https://assets.example.org`。下表的路徑都接在同一來源後。授權、兌換和更新權杖時，`resource` 都要傳完整的 `https://assets.example.org/api/mcp`，換成你的網域，不加結尾斜線。

| 步驟 | 路徑 | 注意事項 |
| --- | --- | --- |
| 探索 | `GET /.well-known/oauth-protected-resource/api/mcp`、`GET /.well-known/oauth-authorization-server` | 前者取得資源與授權伺服器，後者列出端點與支援的驗證方式。收到 401 時可先查看 `WWW-Authenticate` |
| 登記用戶端 | `POST /api/oauth/register`，或使用公開 HTTPS 的用戶端描述文件 | 動態註冊（DCR）用 JSON，最多 16 KiB，`redirect_uris` 須有 1–10 個網址。用戶端描述文件（CIMD）以文件網址當 `client_id` |
| 取得同意 | 瀏覽器開 `/oauth/authorize`，由頁面送 `POST /api/oauth/authorize` | 傳 `client_id`、`response_type=code`、`redirect_uri`、`scope=mcp:read`、`resource`、`code_challenge` 和 `code_challenge_method=S256`。以 `state` 配對請求與回呼 |
| 兌換授權碼 | `POST /api/oauth/token` | 依登記方式驗證用戶端，送 `grant_type=authorization_code`、`code`、原 `redirect_uri`、`code_verifier`、`resource`。授權碼限用一次，5 分鐘有效 |
| 更新 | `POST /api/oauth/token` | 需登記 `refresh_token` 授權方式。傳 `grant_type=refresh_token`、`refresh_token`、`resource` 和用戶端驗證資料 |
| 撤銷 | `POST /api/oauth/revoke` | 傳 `token` 和用戶端驗證資料，撤銷同一次授權衍生的整組權杖。要中斷這個用戶端的所有授權，可從網頁「現在連了哪些」操作 |

- 用戶端驗證支援 `none`、`private_key_jwt`（RS256，需 `jwks_uri`）。DCR 另支援 `client_secret_basic`、`client_secret_post`。兌換、更新和撤銷都用 `application/x-www-form-urlencoded`。每次只用一種驗證方式。
- 返回網址須與註冊內容相符。桌面程式使用 HTTP 本機 IP（`127.0.0.1` 或 `[::1]`）時，註冊和授權的連接埠可不同，`localhost` 不適用這項例外。兌換時仍須用這次授權送出的原網址。
- PKCE 用於核對兌換授權碼的程式。只接受 `S256`，請由 OAuth 函式庫為每次授權產生驗證字串及其挑戰值。存取權杖有效 1 小時，更新權杖有效 30 天。每次換發以新的一組取代舊的一組，避免多個程序同時換發。重新使用舊更新權杖可能導致整組授權被撤銷。

### 傳送與解析

對 `/api/mcp` 使用 Streamable HTTP，每次 POST 都帶 MCP OAuth 存取權杖或 MCP PAT。登入 Cookie、OAuth 更新權杖和「API 整合」的 REST API Token 都不能當作這裡的授權。下列標頭中的占位文字由用戶端從安全儲存區代入。

```http
POST /api/mcp HTTP/1.1
Host: assets.example.org
Authorization: Bearer <MCP_ACCESS_TOKEN_OR_PAT>
Content-Type: application/json
Accept: application/json, text/event-stream
```

依序分開送出下列四個請求。初始化必須單獨送。後續請求可帶 `MCP-Protocol-Version`，值採用第一個回應的 `result.protocolVersion`。每次請求獨立，不需要保留 `MCP-Session-Id`。

**1. 協商版本。**

```json
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"ledger-example","version":"1.0.0"}}}
```

**2. 通知初始化完成。** 這是通知，省略 `id`，預期 HTTP 202。

```json
{"jsonrpc":"2.0","method":"notifications/initialized"}
```

**3. 讀取工具清單。** 從 `result.tools` 取得 `name`、`inputSchema`、`annotations` 和 `securitySchemes`。清單按這次憑證的權限產生，沒有每個帳本各自的清單。

```json
{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
```

**4. 呼叫工具。** 替換 `name` 和 `arguments` 就能使用上面的例子。每個請求用不同的 `id`，字串或安全整數皆可。

```json
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_ledgers","arguments":{}}}
```

HTTP 200 使用伺服器傳送事件（SSE）。下例只保留一筆示意帳本，事件的 `data:` 後面才是 JSON。

```text
event: message
data: {"jsonrpc":"2.0","id":3,"result":{"content":[{"type":"text","text":"{\"items\":[{\"ledgerId\":\"shared\",\"name\":\"家庭\",\"role\":\"editor\",\"isShared\":true,\"readOnly\":false}]}"}]}}
```

先解析事件資料，核對 `id` 和最外層的 `error`。對 `tools/call` 再檢查 `result.isError`，若為 `true`，請讀 `result.content[0].text` 的錯誤文字。成功時把同一欄位再解析一次 JSON，才會得到例子中的 `items`。`tools/list` 可直接讀 `result.tools`。此端點另支援 `ping`，不提供背景任務。單次請求上限 4 MiB，一批最多 100 則訊息，用 `id` 配對回應，不靠順序。

## 錯誤排除

| 現象 | 先做哪一步 |
| --- | --- |
| HTTP 401，`authorization_required` 或 `invalid_token` | 確認帶的是 MCP Bearer 憑證，且帳號仍啟用。OAuth 先更新權杖，已撤銷或無法更新時重新連線。PAT 請檢查到期及撤銷狀態 |
| HTTP 403，`Request Origin is not allowed` | 瀏覽器的 `Origin` 須與網站同源，或列在伺服器 `ALLOWED_ORIGINS`。核對協定、主機和連接埠 |
| HTTP 405、406 或 415 | 405 改用 POST，已授權的 GET、DELETE 均不支援。406 檢查 `Accept` 同時含兩種類型。415 檢查 `Content-Type: application/json` |
| HTTP 400、413 或 429 | 400 檢查 JSON-RPC 結構、協定版本、批次數和初始化是否獨立。413 縮小請求。429 等候後再試，寫入先查是否已成功 |
| OAuth `invalid_scope`、`invalid_request` | 只要求 `mcp:read`，核對完整 `resource`、PKCE S256 和參數是否重複。探索文件無法取得時，請管理員檢查對外 HTTPS 的 `APP_URL` |
| OAuth `invalid_client`、返回網址未註冊或 `invalid_grant` | 先核對 `client_id`、驗證方式和返回網址。授權碼已過期、用過或驗證字串不符時，從 AI 用戶端重啟授權，勿重播舊更新權杖 |
| HTTP 200 卻沒資料，或 `Method not found` | 先解析 SSE 和兩層錯誤。務必帶 `id`，少了會被視為通知而回 202。方法填 `tools/call`，工具名放在 `params.name` |
| `Tool … not found` 或「此連線沒有開啟這項權限」 | 重新執行 `tools/list`，確認工具拼法、部署版本，並檢查正在使用的那一組連線或 PAT 的開關 |
| `Invalid arguments` 或 `pageSize 不可超過 200` | 對照 `inputSchema`，布林和分頁數字不要加引號，檢查必填欄位、列舉值和大小寫。分頁每次最多 200 筆 |
| 「找不到帳本或沒有存取權」或「此帳本為唯讀」 | 重新執行 `list_ledgers`，確認已接受邀請、仍是成員且角色可寫。不要自動改寫到個人帳本 |
| 找不到交易、帳戶或分類，或寫完變成未分類 | 用同一 `ledgerId` 重新查所有頁，區分帳本 ID、帳戶 ID 與交易 ID，核對分類有 `parentId`。錯誤分類要回網頁更正 |
| 「日期格式無效」、「起始日不可晚於結束日」或總額不符 | 檢查日期是否存在、起訖順序、明細和彙總的不同參數名。再核對台幣與原幣、排除統計、發票品項及轉帳 |
| `CrossCurrencyTransfer` | 一般轉帳限同幣別。若要改用分開記錄支出與收入，先確認對收支報表的影響，勿自動拆成兩筆 |
| 沒有可還款的卡、金額過小 | 到「帳戶」核對銀行與信用卡綁定及欠款，使用付款帳戶幣別的正整數，至少每張卡分到 1 單位，先重新試算 |
| 寫入後斷線、逾時或收到舊結果 | 先查同帳本的交易或還款摘要。兩項新增工具共用防重複鍵，確定是同一次操作再以原鍵重試。備註先查現值再決定，避免覆蓋上一版 |

### 核對依據

- [工具定義與輸入規格](../server/internal/mcpserver/tools.go)、[權限與分頁](../server/internal/mcpserver/caller.go)、[帳本範圍](../server/internal/ledger/scope.go)、[查詢條件](../server/db/queries/mcpserver.sql)
- [交易寫入](../server/internal/mcpserver/create.go)、[防重複寫入](../server/internal/mcpserver/idempotency.go)、[還款](../server/internal/mcpserver/repay.go)、[股票](../server/internal/mcpserver/stocks.go)、[收支彙總](../server/internal/reports/load.go)
- [網頁連線指引](../app/mcp/page.tsx)、[權限面板](../components/features/settings/connect/AiSheet.tsx)、[OAuth 設定](../server/internal/mcpauth/core.go)、[授權與換發](../server/internal/mcpauth/tokens.go)、[OAuth 連線和憑證](../server/db/queries/mcpauth.sql)
- [HTTP 契約](../asset_openapi.yaml)、[MCP 請求與事件串流](../server/internal/mcpserver/http.go)、[協定與訊息](../server/internal/mcpserver/message.go)、[工具回應與錯誤](../server/internal/mcpserver/session.go)
