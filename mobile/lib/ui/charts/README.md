# App 的圖表與首頁天空

全部自己畫（CustomPainter），沒有用 `fl_chart`。匯入一個檔就好：

```dart
import 'package:assetpilot/ui/charts/charts.dart';
```

樣子與行為以設計稿 `c-sky` 和施工規格為準，網頁 `components/charts/` 是同一套。

## 首頁

```dart
ApSkyPage(
  hour: home.hour,                       // 帳本時區的時間，決定清晨、白天、黃昏、夜晚
  barBuilder: (context, color) => TopBar(color: color),
  hero: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 6),
      ApSkyHeadline(label: '12 月還能花', value: 7264, hidden: hidden),
      const SizedBox(height: 4),
      ApRoute(data: data, note: note, hidden: hidden),
      const SizedBox(height: 14),
    ],
  ),
  slivers: [...],
)
```

| 元件 | 重點 |
| --- | --- |
| `ApSkyPage` | 捲動外殼。天空跟著內容捲走；頂欄一開始透明，捲動後鋪上天空的顏色，離開天空後換成頁面底色。狀態列圖示的深淺自動跟著換。下拉更新包在外面即可。裡面已經處理狀態列高度，外層不要再放 `SafeArea` |
| `ApSkyHero` | 只有天空，高度跟著內容，下緣多畫 36 融進頁面。自己排版時才用 |
| `ApSkyHeadline` | 大數字。放不下時先縮小，再改用「萬」「億」 |
| `ApRoute` | 航線、預算長條、說明 |
| `ApRouteTable` | 航線的表格版，放進底部面板，由 `ApRoute.onShowTable` 打開 |

`ApRouteData` 和 `/api/home` 的對應：

| 參數 | 來源 |
| --- | --- |
| `year`、`month` | `yearMonth` |
| `daily`、`previousDaily` | 同名欄位 |
| `today` | `current` 為 true 時是 `today` 的日；過去的月份給 null，就沒有飛機 |
| `previousExpense` | `previous.expense` |
| `budget`、`fixedLeft` | `budget.total`、`budget.fixedLeft`；沒設預算給 null |
| `later` | `expenseAfterToday`，日期在今天以後、已經先記好的支出 |
| `fixedByDay` | 知道扣款日的固定支出（幾號 → 金額），點線在那天往上一階。沒給就平均放進剩下的日子 |
| `net` | `net`，沒設預算時顯示 |

- `note` 是圖上方那句話，拖曳時同一個位置變成讀數。隱藏金額時，裡面的金額由呼叫的人換掉。
- 標籤放不下時依重要性省略：超出多少、預算、今天、與上月比較、上月、日期。省略的內容報讀軟體仍然念得到。
- 上個月天數比這個月多時，多出來的那幾天不畫，比較的數字不受影響。

## 圖表

| 元件 | 用在 | 必填 |
| --- | --- | --- |
| `ApLine` | 總資產、股價、績效 | `dates`、`series`（1～4 條） |
| `ApBars` | 月收支（並排）、股利（`stacked: true`，預估那組 `hatched: true`） | `labels`、`series` |
| `ApSegments` | 花在哪裡、持股分布 | `items` |
| `ApHeatmap` | 每日消費 | `year`、`month`、`daily` |
| `ApYearHeatmap` | 一整年每天的收支 | `from`、`to`、`amounts`、`today` |
| `ApSpark` | 清單裡的迷你線 | `values` |

共用的參數：

| 參數 | 說明 |
| --- | --- |
| `heading` | 標題，和「看表格」同一列（`ApLine`、`ApBars`）。放在卡片最上面時建議用這個，上方留白 6 就好 |
| `summary` | 圖上方的一句結論。拖曳時同一個位置變成日期與數值 |
| `hidden` | 隱藏金額。座標、讀數、標籤、表格與報讀文字都不露出；`summary` 也不顯示 |
| `state` | `ApChartState.ready()`、`.loading()`、`.failed(message:, onRetry:)`。已經有資料時再讀取，會留著舊圖並寫「更新中」 |
| `emptyText`、`emptyAction` | 沒有資料時的文字與按鈕（用 `ApChartButton`） |
| `style` | `ApNumberStyle.money()`、`.price`、`.percent` |

- 缺資料給 `null`，線會斷開。不要給 0。
- `ApLine(monthly: true)` 每月一點，橫軸和讀數寫月份。
- `ApLine.rule` 是成本線；`marks` 是買、賣、除息。
- `ApBars.onOpen`、`ApHeatmap.onOpenDay`：第一下看讀數，再點一次才打開。
  頁面要記住選了哪一天時，另外給 `ApHeatmap.selected` 和 `onSelectDay`。
- `ApBars.extra` 是算出來的數字（例如結餘），只寫在讀數與表格。
- `ApYearHeatmap` 放不下時切成好幾段，不左右捲；`onSelected` 把選到的那天交給外面，放手後還看得到。
- 顏色從 `ApChartTheme` 或目前主題的深淺來，字型跟著 `DefaultTextStyle`。

## 操作

水平拖曳看數值（移動超過 8 且比垂直明顯才接手，垂直照常捲頁，iPhone 左緣 20 留給返回）、放手保留 2 秒；鍵盤左右、Home、End、Esc、Enter；報讀軟體先念摘要，再上下滑逐點念。動畫 300 毫秒只播一次，減少動態或正在捲動時直接顯示。

測試：`test/ui/charts/`。
