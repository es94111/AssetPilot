# Node 與 Go 差異紀錄

| 日期 | 模組 | 差異與原因 | 處理 | 驗證 |
| --- | --- | --- | --- | --- |
| 2026-12-22 | money.Round2 | arm64 可能合併浮點運算，改變捨入結果 | 已修正，乘法後顯式轉成 float64 | TestNumbers |
| 2026-12-22 | 固定收支與持股 | 併發寫入可能重複產生交易或超賣 | 簡化資料表已驗證鎖定，完整路由待移植 | TestRecurringGeneratedOnce、TestNoOversell |
| 2026-12-22 | 刪除買進交易 | 待確認刪除是否可能造成負持股 | 尚未驗證，移植時先重現，再確認處理方式 | STK-04 |
| 2026-12-22 | 帳戶建立、讀取、PUT、PATCH 的 `/updatedAt` | 回應為現行請求或前次寫入的時間，兩個測試站在不同毫秒完成 | 只忽略這四個案例的時間值，保留欄位與型別檢查 | TestTimeIgnoreRequiresRealTimestamps、雙 Node 逐筆比對 |
| 2026-12-22 | 還款清單的 `/snapshotAt` | 兩次讀取時各取即時快照 | 只忽略此欄位的時間值，保留格式與型別檢查 | getRepaymentCards/success |
| 2026-12-22 | 儀表板 `/dataStatus/generatedAt` | 組裝儀表板當下呼叫 Date.now() | 此欄位只核對毫秒格式與型別 | getDashboard/success |
| 2026-12-22 | 預算、目標與還款計畫 | 兩站各自寫入建立與修改時間 | 預算讀取、目標新增讀取修改、還款計畫讀取修改各指定 `/createdAt` 和 `/updatedAt`。預算更新只指定 `/updatedAt`，新增還款計畫只指定 `/createdAt` | finance.mjs，各時間欄位須存在且格式與型別一致 |
| 2026-12-22 | 固定收支刪除 | Node 刪除不存在的 ID 仍回 200 | 依目前合約保留冪等回應 | deleteRecurring/invalid |
