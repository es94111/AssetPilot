# 外框

側欄、頂欄、手機底部導覽、頁內分頁和搜尋面板。頁面放在 `app/(shell)/` 裡就會有外框，再宣告 `<PageHeader>`。`(shell)` 只用來分組，不會出現在網址裡。

換頁時外框留著，只換中間的內容。外框裡的狀態要自己處理換頁：面板會自動收起（`ShellContext`），登入者每次換頁都在背景確認一次（`CurrentUserProvider`）。

## 每一頁怎麼寫

```tsx
// app/(shell)/finance/budget/page.tsx
<Suspense fallback={<PageSkeleton />}><BudgetClient /></Suspense>

// BudgetClient.tsx
<div className="space-y-6">
  <PageHeader
    title="規劃"
    month={{ value: month, onChange: setMonth, current: thisMonth }}
    actions={<Button variant="outline">匯出</Button>}
  />
  …
</div>
```

外框負責擺放：

| | 電腦、平板 | 手機 |
| --- | --- | --- |
| 標題、月份、按鈕 | 頂欄左側，捲動時留著 | 內容最上面，跟著捲走 |
| 分頁 | 頂欄下面 | 標題下面，可以橫滑 |

| 屬性 | 說明 |
| --- | --- |
| `title` | 這一頁的 `<h1>`。頁面裡不要再寫一次。有分頁的區寫區名（交易、投資），分頁名稱已經在下面 |
| `month` | `value`、`onChange`；給 `current` 會在看別的月份時出現「回到本月」，`max` 是最晚的月份。`elsewhereOnPhone` 是手機改由頁面自己放 `<MonthSwitch compact>` |
| `actions` | 這一頁自己的按鈕，最多兩顆。「記一筆」由外框負責 |
| `tabs` | 不寫就依網址顯示這一區的分頁；`false` 不顯示 |
| `sky` | `dawn`、`day`、`dusk`、`night`。頂欄變透明，文字用天空的顏色；深色主題自動改用夜晚 |
| `backdrop` | 畫在頂欄和內容後面，從畫面最上面開始 |
| `hideTitleOnPhone` | 手機不顯示標題，報讀軟體仍讀得到。首頁用 |

首頁的天空：

```tsx
<PageHeader title="首頁" hideTitleOnPhone sky={skyAt(home.hour)} backdrop={<Sky />} month={…} />
```

`backdrop` 裡面直接用 `var(--sky)`、`var(--sky-text)`，外框已經設好 `data-sky`。內容自己要換成 `--sky-text`。

### 寬度

內容和頂欄一律用滿整個視窗，沒有上限，右上角的工具永遠貼齊右邊。頁面自己決定排幾欄，名稱和金額才不會離太遠：

| 視窗 | 寫法 | 做法 |
| --- | --- | --- |
| 電腦 ≥ 1200 | `desktop:`、`@media (min-width: 75em)` | 一到兩欄 |
| 寬螢幕 ≥ 1728 | `@media (min-width: 108em)` | 主要的一欄再分成兩欄，或讓卡片並排 |
| 超寬 ≥ 2240 | `@media (min-width: 140em)` | 三欄 |

只有名稱和金額的 `<Row>` 清單，在 `<ul>` 加 `ui-pairs`，寬螢幕會一列放兩個。

只有輸入欄和長段文字要限制寬度，用 `max-w-form`（720）或 `max-w-[42em]`。改版面後，用 1440、1920、2560 三種寬度各看一次。

### 三個注意事項

1. `<PageHeader>` 放在頁面**最外層容器的第一個**，這個容器不能有上邊距、`overflow: hidden`、`position: relative`。否則標題不會對齊頂欄、捲動時留不住，或背景畫不到最上面。
2. 讀取中的畫面（Suspense 的 fallback、骨架）也要有同一個 `<PageHeader>`，標題才不會晚出現。
3. 還沒改版的頁面不用寫。外框會補上區名和分頁，頁面宣告 `<PageHeader>` 之後那一份自動藏起來。

## 其他

- **新增頁面**：在 `navigation.ts` 的 `SECTIONS` 加一列，側欄、分頁、「更多」和搜尋都會有。圖示在 `navIcons.ts`，搜尋的同義詞在 `searchIndex.ts`。
- **帳本邀請**：外框讀一份，`useInvites()` 給首頁、鈴鐺和帳本頁共用，不要自己再讀一次。
- **打開記一筆**：`useShell().quickAdd()`，檢視者會看到原因。
- **固定在底部的東西**（批次操作列、提示）：`bottom: calc(var(--shell-bottom) + 12px)`。這個變數在 `:root` 上，手機是底部導覽加安全區，其他是 0，鍵盤打開時也是 0。
- **斷點**：手機 < 600、平板 600～1199、電腦 ≥ 1200，用 `em` 寫（37.5em、75em），使用者放大字級時才會跟著換。高度不到 480px 的橫放手機算手機。
- **合併兩個都改過文字的分支之後**，一定要跑 `node tools/i18n-usage.mjs --write` 和 `node tools/generate-shared-i18n.mjs`。Git 會把兩段 `ui` 都留下而且不報衝突，後面的會蓋掉前面的；`npm test` 裡的 `check:i18n` 會擋下來。
