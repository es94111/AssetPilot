# App 共用元件

新介面的頁面只要一行 `import 'package:assetpilot/ui/ui.dart';`（或相對路徑），就有下面全部的元件、顏色和尺寸。
畫面範例都在 `test/ui/gallery_test.dart`，要存成圖：

```bash
AP_SHOTS=/tmp/shots flutter test test/ui/gallery_test.dart
```

## 先記住這幾條

- 顏色只用 `context.ap.xxx`（例如 `context.ap.text2`），尺寸與字級只用 `ApType`、`ApCorner`、`ApLayout`、`ApTime`、`ApShadow`。不寫色碼、不用 `Colors.xxx`。少了就加進 `shared/design/tokens.json` 再重新產生，並在 `palette.dart` 的 `_swapGain` 補一行。
- `ApType` 不含字型名稱和顏色。直接給 `Text` 沒問題，會繼承 Barlow；用 `TextSpan`、`TextPainter` 時要先和 `DefaultTextStyle.of(context).style` 合併。
- 金額一律用 `ApMoney`／`ApChange`，才會跟著「隱藏金額」和「漲跌顏色」變。
- 按得到的東西至少 48×48，只有圖示的按鈕一定要給 `label`。
- 不自己判斷 iPhone 或 Android，差異都在 `platform.dart`、`scaffold.dart`、`nav_bar.dart`。
- 清單沒有進場動畫，不要用舊的 `StaggerIn`。
- 等存檔或刪除做完才關掉自己時用 `apClose(context, 值)`，不用 `Navigator.pop`：等的時候可能點了通知，最上面已經是別頁。

## 頁面骨架 `scaffold.dart`

```dart
ApScaffold(
  title: '交易',
  actions: [ApIconButton(icon: ApIcons.search, label: '搜尋', onPressed: _search)],
  body: Builder(
    builder: (context) => ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, ApScaffold.bottomPadding(context)),
      children: [...],
    ),
  ),
)
```

- `bottomPadding` 要用 `Builder` 裡面的 `context`，否則拿不到導覽列的高度，最後一列會被膠囊蓋住。
- 主要清單不要自己給 `controller`，iPhone 點狀態列才會回到頂端。
- 能返回時自動出現返回鍵。首頁的帳本切換放 `titleWidget`，天空放 `background`，頂欄文字顏色用 `barColor`。
- 固定在底部的「存好」放 `bottom`。
- 底部導覽打開的頁面，`title` 上面會自動寫帳本名稱（只有一本帳的人不寫），由 `app.dart` 的 `ApRootTitle` 包上去。用 `titleWidget` 的頁面自己包 `LedgerTitle`（`screens/ledger_title.dart`）。
- 頁面不要再放浮動新增按鈕，導覽中間的＋會處理。

沒改用 `ApScaffold` 的舊頁面也能用，內容會停在膠囊上面，不會被蓋住。

## 金額 `money.dart`

| 要顯示 | 寫法 |
| --- | --- |
| 交易金額 | `ApMoney.flow(170, ApFlow.expense)` → `−170`；收入 `+` 藍色；轉帳不寫正負 |
| 餘額、總計 | `ApMoney(12345)`；外幣 `ApMoney(12.5, currency: 'USD')` |
| 頁面最大的數字 | `ApMoney.hero(7264)`，放不下先縮小，再改成萬、億 |
| 窄的地方 | 加 `fit: true` |
| 股票漲跌 | `ApChange(amount: 6543, percent: .82)` → `+6,543 ▲0.82%`；單獨放加 `tag: true` |
| 頂欄的眼睛 | `ApHideAmountsButton()` |

`flow` 的數字給正數，正負號由 `ApFlow` 決定。圖表軸或句子需要純文字時用 `formatShort`、`formatMoney`，
這些不會自動隱藏，要自己看 `amountsHidden`。設定頁的漲跌顏色用現成的 `ApGainColorSetting()`。

## 分類 `category_style.dart`

`ApCategoryBadge(name: '午餐', parent: '餐飲', color: 資料庫色碼, kind: 'expense')`。
只要圖示或顏色時用 `categoryStyle(...)`，再取 `.icon`、`.color(context.ap)`。
規則和網頁相同；改 `shared/design/categories.json` 時，`category_table.dart` 要一起改，測試會檢查。
不是分類的圖示方塊用 `ApIconBadge(icon: ApIcons.wallet)`。

## 卡片與清單 `card.dart`、`ticket.dart`

- `ApCard(child: ...)`：一般卡片。卡片裡不要再放卡片。
- `ApCard.rows(header: ApCardHeader(title: '最近交易', link: '全部', onLink: ...), rows: [...])`：分隔線預設從文字開始；列前面沒有圖示時給 `dividerInset: 16`。
- `ApRow(leading:, title:, subtitle:, amount:, note:, onTap:)`：一列 64 高。字級放大時金額自動換到下一行。設定頁的列用 `chevron: true`。主行後面的小標放 `tags`。
- `ApDaySliver(date:, today:, expense:, rows:)`：放在 `CustomScrollView`，日期標題會黏在頂端。
- `ApTicketStack(header:, tickets: [ApTicket(...)], footer:)`：接下來要付的錢。`footer` 放「還有 4 筆」這種一句話。

## 按鈕與選擇 `controls.dart`、`segments.dart`

- `ApButton`：主要動作，一個畫面一顆。`.soft` 卡片裡的主要動作（引導卡、邀請卡，和網頁的 `secondary` 相同）、`.outline` 次要、`.text` 文字、`.danger` 刪除、`.dangerSolid` 刪除的最後確認。整列的加 `large: true`，存檔中給 `busy: true`。
- `ApIconButton(icon:, label:, badge: 3)`。
- `ApChip`：篩選。會打開選單的加 `dropdown: true`，可以移除的給 `onRemove`。
- `ApSegmented<T>`：2～4 個互斥的選項，例如支出、收入、轉帳。
- `ApTabs`：同一頁的分頁，太多時可以左右滑。

## 表單 `field.dart`

`ApField`（標題在上、錯誤在下）、`ApSelect<T>`、`ApSearchField`、`ApSwitchRow`。
自訂內容的欄位用 `ApFieldFrame` 包起來，外觀才一致。只要選單不要欄位時用 `apPickOption<T>(...)`。

## 面板、提示與狀態 `sheet.dart`、`feedback.dart`、`progress.dart`

- `apShowSheet(context, title:, builder:, doneLabel:, onDone:)`：底部面板。按鈕要隨內容變成不能按時，自己開面板並放 `ApSheet`。
- `apToast(context, '已刪除', onAction: 復原)`：成功 5 秒、有動作 8 秒、`ApToastKind.error` 留到使用者關閉。
- `ApEmptyState`、`ApErrorState(onRetry:)`、`ApSkeleton.rows()`（超過 300 毫秒才出現；放在 `ApCard` 裡）。
- `ApProgress(value: .78, kept: .05, today: .77)`：都是 0～1；`kept` 是預留的斜線段，`today` 是今天的刻度，`value` 超過 1 自動換成超支的樣子。

## 平台習慣 `platform.dart`

- `apPickDate(context, initial:)`：iPhone 滾輪、Android 月曆，都有今天和昨天。
- `await apConfirm(context, title:, confirmLabel: '刪除', danger: true)`：按下確認才是 true。
- `ApSwitch`、`ApRefresh(onRefresh:, child:)`。
- `apHaptic(ApHaptic.saved)`：只有存檔成功、沒有存成、切換類型、開關、刪除確認五個時機。長按不用加，`InkWell` 自己會震；
  數字鍵盤、分頁、捲動、讀完資料都不震。

## 動態 `motion.dart`

只在使用者做了事、或同一個東西換了內容時動，第一次出現不動。時間用 `apTime(context, ApTime.xxx)`，減少動態時自動變成零。

| 要做什麼 | 寫法 |
| --- | --- |
| 展開、收合 | `ApExpand(open:, child:)`；裡面有輸入欄加 `keep: true` |
| 總數變了要看得出來 | `ApMoney.hero(total, key: ValueKey(月份), live: true)`，直接換成新的，底色亮 1.6 秒 |
| 按住縮小 | `ApButton` 和＋已經有，其他用 `ApPress` |
| 平板右半邊換另一筆 | `ApSwap(id:, child:)`，第一次出現不動 |
| 自己畫的對話框 | `apShowDialog(context, builder:)`，不直接用 `showDialog`。是非題用 `apConfirm` |

- 金額不滑動、不滾動，也不要用 `AnimatedSwitcher` 包：按下隱藏金額後，舊的數字還會留在畫面上。
- 不要用 `AnimatedSize`：時間給零時（減少動態）大小一變就會丟例外。
- 不要用 `repeat()`：分頁切走以後還會一直重畫，測試的 `pumpAndSettle` 也等不到結束。

## 圖示 `icons.dart`

用 `ApIcons.xxx`（Lucide，300 粗細）。`ApIconsBold` 只給導覽選取中的那一格。
名稱要直接寫在程式裡，不能用字串去組，打包時才會只留下用到的圖示。

## 導覽 `shell.dart`、`nav_bar.dart`、`nav_editor.dart`

由 `app.dart` 使用，頁面不用碰。新增分頁要改三處：`home_preferences.dart` 的 `mobileNavigationIds`、
`nav_editor.dart` 的 `apDestination`、`app.dart` 的 `_destinationPage`。
