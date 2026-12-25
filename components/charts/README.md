# 圖表元件

全部是 SVG，沒有用任何圖表套件（新增的執行套件：0）。計算在 `lib/chartScale.ts`、`lib/chartRoute.ts`、`lib/skyArt.ts`，都有單元測試。每個參數的說明寫在型別的註解裡。

| 元件 | 用在 | 必要參數 |
| --- | --- | --- |
| `SkyStage` | 天空和內容在同一層時：天空鋪在主視覺、右欄卡片後面 | `hour` |
| `SkyProvider`＋`SkyBackdrop` | 天空和內容不同層時，例如首頁要鋪到頂欄後面：外面包 `SkyProvider`，`<PageHeader backdrop>` 放 `SkyBackdrop` | `hour` |
| `SkyHero` | 還能花多少、航線、預算長條。`corner` 放在標題右邊 | `data`（`GET /api/home` 整包傳入） |
| `Line` | 總資產、股價、績效（最多 4 條） | `dates`、`series` |
| `Bars` | 月收支並排、股利疊加（預估用斜線） | `series`、`groups` |
| `Candles` | 台股日、週、月 K 線與買賣點。放不下時只畫最近的 | `name`、`candles`、`labelOf` |
| `Segments` | 支出分類、持股分布：前五名＋其他 | `name`、`items` |
| `Heatmap` | 每日消費：單月 `month`，整年 `from`、`to`。收入用 `tone="income"` | `amounts`、`today` |
| `Deltas` | 兩段期間的增減：往右是多、往左是少，每列直接寫出數字 | `items`、`before`、`color` |
| `Spark` | 清單裡的小走勢線 | `values` |

```tsx
<SkyStage hour={home.hour}>
  <Topbar />                                {/* 有字的地方加 data-quiet，雲和星星會避開 */}
  <SkyHero data={home} hidden={hidden} budgetHref="/finance/budget" categoriesHref="/finance/reports" />
  <Cards />
</SkyStage>

<Deltas items={[{ id: 'home', name: '居住', before: 17599, after: 19449, change: 1850 }]} before="上月同期" color="var(--expense-chart)" />

<Line dates={dates} series={[{ id: 'total', name: '總資產', values }]} hidden={hidden}
  conclusion={(money) => `比上月底多 ${money(42180)}`} />
```

## 共同行為

- **狀態**：`state="loading"`、`state="error"` 加 `onRetry`；沒有資料時寫 `emptyText`、`emptyAction`；`updating` 會留著舊圖。
- **看數值**：滑鼠滑過、手指水平拖曳（移動 8px 才接管，垂直仍可捲頁，放手留 2 秒）、鍵盤左右鍵與 Home、End、Esc。月曆多了上下鍵。數值固定在圖上方，拖曳時高度不變。
- **報讀**：圖是一個 `slider`，先唸一句摘要，移動時唸那一天的數值。每張圖都能「看表格」。
- **隱藏金額**：`hidden` 會遮住座標、數值、表格與報讀文字。結論裡有金額時一定要用函式寫法，不然遮不到。百分比不遮。
- **幣別**：金額預設台幣，其他幣別給 `currency`。不到最小單位的金額寫「< US$0.01」，不會看起來像 0。
- **點一下**：`onPick` 的第二個參數是 `key` 或 `pointer`。鍵盤移動時已經聽過數值，可以按 Enter 就直接打開；滑鼠和手指建議先選取、再打開。
- **缺資料**：`null` 會讓線斷開，不會當成 0。
- **字級 200%**：圖會加高。放不下的標籤依重要性省略，內容仍在報讀文字與表格裡。

## 航線的規則

| 情況 | 畫面 |
| --- | --- |
| 預算內 | 點線從今天接到月底的預算。`upcoming` 裡的固定支出放在扣款日，其餘平均分配 |
| 還沒超出，但扣掉固定支出會超出 | 「本月預計超出」，超過預算線的部分是琥珀色 |
| 已經超出 | 「本月超出」＝已花 − 預算，**不含**還沒扣的固定支出，和 API 的 `left` 不同 |
| 沒有預算 | 主數字是結餘，沒有點線與終點，地平線是一條細線 |
| 過去的月份 | 沒有飛機，線走到月底，主數字是那個月的結餘 |

手機寬度不顯示收入、支出、結餘，頁面要自己放卡片（設計稿是「本月結餘｜總資產」）。

## 展示頁（不進正式版）

`tools/charts-demo/` 是獨立的小專案，正式建置只看根目錄的 `app/`，不會包含它。

```bash
node node_modules/next/dist/bin/next build --webpack tools/charts-demo   # 或把 build 換成 dev 邊改邊看
node tools/charts-demo/shots.mjs <輸出資料夾> 360,834,1440 light,dark 100,200   # 截圖，並列出重疊或超出畫面的字
node tools/charts-demo/check.mjs                                               # 滑鼠、鍵盤、觸控、隱藏金額、動畫、無障礙
```
