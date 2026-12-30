# 共用元件

顏色、字級、圓角、陰影的數值都在 `shared/design/tokens.json`，改完執行 `npm run design:generate`。程式裡不寫色碼，也不用 Tailwind 內建的顏色（`bg-red-500`）。

| 要什麼 | 寫法 |
| --- | --- |
| 底色、文字、線 | `bg-surface`、`bg-surface2`、`text-text`、`text-text2`、`border-line`、`border-line-strong` |
| 主色 | `bg-accent text-on-accent`、`text-accent-text`、`bg-accent-soft` |
| 字級（含行高、粗細） | `type-hero`、`type-amount-large`、`type-title`、`type-section`、`type-row`、`type-body`、`type-sub`、`type-tiny` |
| 圓角、陰影 | `rounded-control`、`rounded-card`、`rounded-sheet`、`rounded-pill`、`shadow-card`、`shadow-float` |
| 寬度 | `max-w-form`（輸入欄、長段文字）、`max-w-content`（只有登入前的公開頁）、`w-panel` |
| 換版面的寬度 | `tablet:`（600）、`desktop:`（1200） |

## 金額

`<Money>`：所有金額。支出、收入、轉帳用 `kind`，正負號與顏色會自己決定；合計與餘額不給 `kind`。幣別（`US$`）在清單裡和數字一樣大，主數字（`fit` 或 `type-hero`、`type-amount-large`、`type-amount-mid`）才縮成一半。大數字加 `fit`，放不下時先縮字，再寫成「萬、億」，父層要有寬度。會跟著「隱藏金額」。

```tsx
<Money value={270} kind="expense" />              // −270
<Money value={68500} kind="income" />             // +68,500，藍色
<Money value={7264} symbol fit className="type-hero" />
<Money value={-1247.78} currency="USD" />         // −US$1,247.78
```

`<Change>`：漲跌。紅漲綠跌或相反由設定決定，不要自己選顏色。`tag` 加淡色底。

```tsx
<Change value={12640} percent={3.81} />
<Change percent={-3.81} tag />
```

圖表座標、`aria-label` 這類純文字用 `lib/money.ts` 的 `formatMoney`、`formatShort`，並先用 `useHideAmounts()` 判斷要不要換成 `•••••`。

## 分類

`<CategoryIcon>`：由名稱決定圖示和顏色，旁邊一定要有分類名稱。圖表要顏色時用 `categoryColor(categoryStyle({ … }).tone)`。

```tsx
<CategoryIcon name="捷運" parent="交通" color={category.color} kind="expense" />
```

## 版面

`<Card>`、`<CardHeader>`：一組相關內容。右邊的連結寫目的頁的名稱。放清單時用 `padded={false}`。

```tsx
<Card padded={false}>
  <CardHeader title="最近交易" link={{ href: '/finance/transactions', label: '交易' }} className="px-4 pt-4" />
  <DateHeader date="2026-12-24" today={today} total={-306} />
  <Row icon={<CategoryIcon name="捷運" parent="交通" />} title="捷運" detail="悠遊卡" amount={<Money value={36} kind="expense" />} href="…" />
</Card>
```

`<Row>`：清單的一列。給 `href` 或 `onClick` 就整列能按，這時 `trailing` 不要放按鈕。

`<DateHeader>`：依日期分組的標題，捲動時停在上緣。外框有固定頂列時，在外框設定 `--sticky-top`。放在橫向捲動的容器裡就不會停住。

`<Ticket>`、`<TicketPart>`：接下來要付的錢、記帳前的確認。一段一個 `TicketPart`。

```tsx
<Ticket>
  <TicketPart><h2 className="type-section">接下來 7 天</h2></TicketPart>
  <TicketPart>…</TicketPart>
</Ticket>
```

## 動作

`<Button>`：`variant` 有 `default`（實心，一個畫面一顆）、`outline`、`secondary`、`ghost`（文字）、`danger`（真的會刪除的那一步）、`destructive`（打開刪除確認）。送出中用 `loading`。換頁用 `<Link className={buttonVariants({ variant: 'outline' })}>`。

`<IconButton label="編輯" icon={<Pencil />} />`：只有圖示的按鈕，`label` 必填。

`<Chip selected onClick>`：可以多選的篩選條件，選取後出現 ✕。

`<Segmented>`：二到四個互斥的選項，馬上生效。

`<Tabs>`：同一層的幾個頁面，`current` 由網址算出來。

```tsx
<Segmented label="類型" value={kind} onChange={setKind} options={[{ value: 'expense', label: '支出' }, { value: 'income', label: '收入' }]} />
<Tabs label="投資" current="portfolio" items={[{ id: 'portfolio', label: '持股', href: '/stocks/portfolio' }]} />
```

## 輸入

`<Field>`、`<TextareaField>`、`<SelectField>`：標籤一直看得到，`hint` 是輸入前的說明，`error` 寫怎麼改。自己做的控制項用 `<FieldFrame>` 包起來，並套 `controlClass`。`Input.tsx` 和 `Select.tsx` 是舊寫法，下方固定留白，新的程式不要用。

`<SearchField>`：搜尋框，`onChange` 直接給文字。

`<Switch>`：按了馬上生效的設定。

```tsx
<Field label="金額" inputMode="decimal" suffix="元" error={errors.amount} />
<SelectField label="帳戶" options={accounts.map(({ id, name }) => ({ value: id, label: name }))} />
<Switch label="繳款提醒" hint="繳款日前三天通知" checked={on} onChange={setOn} />
```

## 浮層

`<Sheet>`：看明細、編輯、篩選。手機從底部滑出，600px 以上在右邊。返回鍵、往下拉、Esc 都會關閉。面板裡要換頁就直接換，不要先關再換，否則換頁會被取消。

```tsx
<Sheet open={open} onOpenChange={setOpen} title="午餐" footer={<Button>儲存</Button>}>…</Sheet>
```

`<Dialog>`：需要馬上回答的小視窗。按鈕寫動作的名稱（「刪除」），不要寫「確定」。

`<Presence>`：「有才顯示」的面板和對話框都包在裡面，關閉時才會播完離場再拿掉。漏了包，`tests/lib/presence.test.ts` 會擋下來。關閉的那 150 毫秒按到什麼都不算。點另一列會在原地換內容的明細加 `swap`。不是用 `<Sheet>` 做的面板，最外層放 `{...useLeaving()}`。

```tsx
<Presence>{asking && <DeleteDialog item={asking} onClose={() => setAsking(null)} />}</Presence>
```

`useToast()`：操作結果。成功 5 秒、有按鈕 8 秒、錯誤留到關閉。外框的 `--shell-bottom` 會讓通知停在底部導覽上面。

```tsx
const show = useToast();
show('已刪除「午餐」', 'success', { action: { label: '復原', onClick: restore } });
```

## 動態

只在使用者做了事、或同一個東西換了內容時動，第一次出現不動。能用 CSS 就用 CSS，時間用 `var(--m-…)`；要用 `element.animate()` 時走 `lib/motion.ts`，會自己處理「減少動態效果」。

`<ListMotion version scope>`：清單多一筆、少一筆、換順序時，其他列滑過去，剛記的那一列亮一下。`version` 是內容的第幾版，`scope` 是現在看的是哪一份（月份、篩選），換一份時不動。列加 `data-move={id}` 和 `data-version`。

`<Live value of>`：會跟著記帳變動的重要數字，變了就亮一下。金額不滾動，中間的數字都是假的。隱藏金額時不亮。

`<Collapse open>`：清單裡按一列才展開的內容，按鈕自己寫 `aria-expanded`。有標題、自成一塊的用 `<Disclosure>`。

```tsx
<ListMotion version={list.revision} scope={month}>
  {rows.map((row) => <Row key={row.id} data-move={row.id} data-version={row.updatedAt} … />)}
</ListMotion>
<Live value={total} of={month}><Money value={total} symbol /></Live>
```

## 高對比模式

系統會拿掉底色和陰影，所以「選到哪一個」不能只靠底色：加 `forced-colors:` 的 2px `Highlight` 框或底線。共用元件都有了，自己做的選項要自己加。

## 狀態

`<EmptyState>`：還沒有資料，附一顆做下一步的按鈕。卡片裡的一小塊用 `compact`。

`<ErrorState onRetry>`：一塊內容讀不到。整頁讀不到用 `<LoadErrorState error onRetry>`，會分辨登入過期、沒有權限、連不上網路與伺服器出錯。有 `error` 就傳進來，說明才會對。按鈕一律叫「再試一次」（`ui.core.tryAgain`）。

`<Skeleton>`、`<SkeletonRows>`：載入中，300 毫秒後才出現。自己排的灰塊用 `<Loading>` 包起來。

`<Progress>`：預算用 `kind="budget"`，80% 起變色、超過加斜線；存錢目標用 `kind="goal"`。`kept` 是已經排定的支出，`today` 是今天的位置（0～1）。

```tsx
<Progress label="餐飲預算" value={8600} max={10000} today={0.77}>用了 86%</Progress>
```

## 一次看全部

`gallery.dev.tsx` 擺出全部元件，沒有頁面匯入它，所以不會進正式版。要看時建立 `app/ui-gallery/page.tsx`，內容是下面這行，開 `/ui-gallery`，看完刪掉，不要提交。

```tsx
export { default } from '@/components/ui/gallery.dev';
```
