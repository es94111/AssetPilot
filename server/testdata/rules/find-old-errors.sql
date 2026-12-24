-- 找出舊版規則可能寫錯的紀錄。只讀取，不修改任何資料。
--
-- 使用方式（先備份，再用唯讀交易執行；結果存成 CSV 用試算表開啟）：
--   psql "$DATABASE_URL" --csv -f server/testdata/rules/find-old-errors.sql > 可能寫錯的紀錄.csv
--
-- 每一列是一筆要人工核對的紀錄。「把握」有兩種：
--   確定    紀錄本身互相矛盾，或和法規不符，一定有一邊是錯的。
--   待確認  看起來像舊版的錯誤，也可能是使用者自己的安排，請對照券商或銀行的對帳單。
-- 建議的處理順序：負持股 → 配股 → 定期定額 → 股利 → 稅與台幣金額。前面的股數改對了，後面有些列會自己消失。
-- 判斷用的規則和程式相同：lib/twStockTaxRules.ts（債券 ETF）、lib/stockDividendSync.ts（股利金額與配股）、
-- lib/stockHelpers.ts 的 FROM_DIVIDEND_SQL（配股的買進）。規則改變時這裡要一起改。
-- 查不出來的：除息日賣光而漏掉的股利（重新同步就會補上），以及被看錯類型的匯入交易（通常會出現在「收盤持股為負」）。
--
-- 只看一位使用者時，把下面的 WHERE true 改成 WHERE id = '使用者識別碼'。
BEGIN TRANSACTION READ ONLY;

WITH people AS (
  SELECT id FROM users WHERE true
), trades AS (
  SELECT t.*, s.symbol, upper(COALESCE(s.market, 'TW')) = 'US' AS us, COALESCE(s.stock_type, 'stock') AS kind,
         CASE WHEN t.type = 'buy' THEN t.shares ELSE -t.shares END AS delta
    FROM stock_transactions t JOIN stocks s ON s.id = t.stock_id AND s.user_id = t.user_id
   WHERE t.user_id IN (SELECT id FROM people)
), given AS (
  -- 有配股的股利，減去連結的買進之後還差幾股。
  SELECT d.id, d.user_id, d.stock_id, d.date, s.symbol, d.stock_dividend_shares - COALESCE((
           SELECT SUM(t.shares) FROM trades t WHERE t.user_id = d.user_id AND t.linked_dividend_id = d.id AND t.type = 'buy' AND t.price = 0), 0) AS shares
    FROM stock_dividends d JOIN stocks s ON s.id = d.stock_id AND s.user_id = d.user_id
   WHERE d.user_id IN (SELECT id FROM people) AND d.stock_dividend_shares > 0
), short AS (
  SELECT *, row_number() OVER (PARTITION BY user_id, stock_id, date, round(shares, 3) ORDER BY id) AS n FROM given WHERE shares >= 0.001
), loose AS (
  -- 單價 0、對不到股利紀錄編號的買進。
  SELECT t.*, row_number() OVER (PARTITION BY t.user_id, t.stock_id, t.date, round(t.shares, 3), COALESCE(t.linked_dividend_id, '') ORDER BY t.id) AS n
    FROM trades t WHERE t.type = 'buy' AND t.price = 0 AND NOT EXISTS (SELECT 1 FROM given g WHERE g.user_id = t.user_id AND g.id = t.linked_dividend_id)
), pairs AS (
  SELECT h.id AS dividend_id, l.id AS trade_id FROM short h JOIN loose l ON l.user_id = h.user_id AND l.stock_id = h.stock_id AND l.date = h.date
     AND round(l.shares, 3) = round(h.shares, 3) AND l.n = h.n AND COALESCE(l.linked_dividend_id, '') = ''
), unbooked AS (
  -- 只有股利紀錄、沒有買進的配股，和 lib/moneyDecimal.ts 的 unbookedStockDividendBuys 相同。
  SELECT id, user_id, stock_id, symbol, date, LEAST(shares, SUM(shares) OVER (PARTITION BY user_id, stock_id ORDER BY date, id) - COALESCE((
           SELECT SUM(l.shares) FROM loose l WHERE l.user_id = h.user_id AND l.stock_id = h.stock_id AND l.note ~ '\[SYNTH\] 股票股利|股票股利配發'
              AND l.id NOT IN (SELECT trade_id FROM pairs)), 0)) AS shares
    FROM short h WHERE id NOT IN (SELECT dividend_id FROM pairs)
), paid AS (
  SELECT d.id, d.user_id, d.stock_id, d.date, d.note, s.symbol, upper(COALESCE(s.market, 'TW')) = 'US' AS us, s.current_price,
         COALESCE(d.cash_dividend, 0) AS cash, COALESCE(d.stock_dividend_shares, 0) AS given,
         d.note LIKE '%自動同步（每股$%' AS auto,
         substring(d.note FROM '每股\$([0-9]+\.?[0-9]*(?:[eE]-?[0-9]+)?)')::numeric AS per_share,
         COALESCE(substring(d.note FROM '每千股配([0-9]+\.?[0-9]*(?:[eE]-?[0-9]+)?)股')::numeric, 0) AS per_1000,
         -- 除權息日前一天的持股，加上只有股利紀錄、沒有買進的舊配股，和持股頁相同。
         (SELECT COALESCE(SUM(t.delta), 0) FROM trades t WHERE t.stock_id = d.stock_id AND t.user_id = d.user_id AND t.date < d.date)
         + (SELECT COALESCE(SUM(u.shares), 0) FROM unbooked u WHERE u.shares > 0 AND u.stock_id = d.stock_id AND u.user_id = d.user_id AND u.date < d.date) AS held
    FROM stock_dividends d JOIN stocks s ON s.id = d.stock_id AND s.user_id = d.user_id
   WHERE d.user_id IN (SELECT id FROM people)
), expected AS (
  -- 台股現金捨去到元，美股到分。配股只有整數股，不滿一股的由公司折付現金，使用者會自己加進現金裡。
  SELECT *, CASE WHEN us THEN round(GREATEST(held, 0) * per_share, 2) ELSE floor(GREATEST(held, 0) * per_share) END AS right_cash,
         floor(GREATEST(held, 0) * per_1000 / 1000) AS right_given,
         CASE WHEN held > 0 AND held * per_1000 % 1000 > 0 THEN GREATEST(10, COALESCE(current_price, 0)) ELSE 0 END AS rest_cash
    FROM paid WHERE auto AND per_share IS NOT NULL
), doubled AS (
  -- 金額或配股相近的手動紀錄，條件和 lib/stockDividendSync.ts 的 similar 相同：台股可能扣過匯費與補充保費，美股可能扣過預扣稅。
  -- 每季配一樣多時會對到好幾次，所以手動的只對前面最近的那一次，自動的也只對後面第一筆。
  SELECT m.*, a.id AS auto_id, a.date AS auto_date, row_number() OVER (PARTITION BY m.user_id, m.id ORDER BY a.date DESC, a.id) AS nearest,
         row_number() OVER (PARTITION BY a.user_id, a.id ORDER BY m.date, m.id) AS first
    FROM paid a JOIN paid m ON m.user_id = a.user_id AND m.stock_id = a.stock_id AND NOT COALESCE(m.auto, false)
     AND m.date BETWEEN a.date AND to_char(to_date(a.date, 'YYYY-MM-DD') + 120, 'YYYY-MM-DD')
     AND (a.cash > 0 AND CASE WHEN a.us THEN m.cash BETWEEN a.cash * 0.7 - 0.01 AND a.cash + 0.01
                              ELSE m.cash BETWEEN GREATEST(a.cash - 30 - a.cash * 0.0211, a.cash / 2) AND a.cash + 1 END
          OR a.given > 0 AND floor(m.given) = a.given)
   WHERE a.auto
), closing AS (
  SELECT user_id, stock_id, symbol, date, SUM(SUM(delta)) OVER (PARTITION BY user_id, stock_id ORDER BY date) AS held
    FROM (SELECT user_id, stock_id, symbol, date, delta FROM trades
          UNION ALL SELECT user_id, stock_id, symbol, date, shares FROM unbooked WHERE shares > 0) all_changes GROUP BY user_id, stock_id, symbol, date
), planned AS (
  SELECT t.*, r.frequency AS every,
         CASE r.frequency WHEN 'weekly' THEN 'week' WHEN 'monthly' THEN 'month' WHEN 'yearly' THEN 'year' ELSE 'day' END AS unit
    FROM trades t JOIN stock_recurring r ON r.id = t.recurring_plan_id AND r.user_id = t.user_id
   WHERE t.type = 'buy' AND t.period_start_date ~ '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$'
), periods AS (
  SELECT *, to_char(date_trunc(unit, to_timestamp(period_start_date, 'YYYY-MM-DD') AT TIME ZONE current_setting('TimeZone')), 'YYYY-MM-DD') AS period FROM planned
), posted AS (
  SELECT x.*, to_char(date_trunc(CASE r.frequency WHEN 'weekly' THEN 'week' WHEN 'monthly' THEN 'month' WHEN 'yearly' THEN 'year' ELSE 'day' END,
           to_timestamp(x.scheduled_date, 'YYYY-MM-DD') AT TIME ZONE current_setting('TimeZone')), 'YYYY-MM-DD') AS period
    FROM transactions x JOIN recurring r ON r.id = x.source_recurring_id AND r.user_id = x.user_id
   WHERE x.user_id IN (SELECT id FROM people) AND x.is_fx_fee = 0 AND x.scheduled_date ~ '^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$'
), found AS (
  -- 1. 第一個收盤持股為負的日子。常見原因是漏了買進，或匯入時看不懂的類型被當成賣出。
  SELECT 1 AS sort, '收盤持股為負' AS check_name, '確定' AS certainty, user_id, symbol, date, '' AS id,
         trim_scale(held)::text || ' 股' AS current_value, '不小於 0' AS right_value
    FROM (SELECT *, row_number() OVER (PARTITION BY user_id, stock_id ORDER BY date) AS n FROM closing WHERE held < 0) c WHERE n = 1

  UNION ALL -- 2. 有配股的股利，但沒有對應的買進。程式會用成本 0 補上這些股票，股數和對帳單相同就不用處理。
  SELECT 2, '配股沒有對應的買進', '待確認', user_id, symbol, date, id, trim_scale(shares)::text || ' 股', '股數和對帳單相同就不用處理'
    FROM unbooked WHERE shares > 0

  UNION ALL -- 3. 自動同步的金額或配股，和除權息日前一天的持股不符。舊版把配股記到小數，不滿一股的也列在這裡。
  -- 舊版的現金四捨五入，和捨去只差 1 元，為數眾多又不影響判斷，所以差 1 元以內不列。
  SELECT 3, '股利和前一天的持股不符', '確定', user_id, symbol, date, id,
         '現金 ' || trim_scale(cash) || '、配股 ' || trim_scale(given), '現金 ' || trim_scale(right_cash) || '、配股 ' || trim_scale(right_given)
    FROM expected WHERE cash < right_cash - CASE WHEN us THEN 0.011 ELSE 1 END OR cash > right_cash + rest_cash + CASE WHEN us THEN 0.011 ELSE 1 END OR given <> right_given

  UNION ALL -- 4. 查不到除權明細時，舊版把「權值加息值」整筆當成現金。這筆殖利率超過 8%，請對照股利通知單。
  SELECT 4, '可能把權值當成現金股利', '待確認', user_id, symbol, date, id, '每股 ' || trim_scale(per_share), '低於股價的 8%'
    FROM paid WHERE auto AND NOT us AND given = 0 AND current_price > 0 AND per_share > current_price * 0.08

  UNION ALL -- 5. 同一次股利可能記了兩次：自動同步一筆，120 天內又有手動的一筆。升級後重新同步也可能造成。
  SELECT 5, '可能重複的股利', '待確認', user_id, symbol, date, id,
         concat_ws('、', CASE WHEN cash > 0 THEN '現金 ' || trim_scale(cash) END, CASE WHEN given > 0 THEN '配股 ' || trim_scale(given) END), '和 ' || auto_date || ' 的 ' || auto_id || ' 只留一筆'
    FROM doubled WHERE nearest = 1 AND first = 1

  UNION ALL -- 6. 同一個計畫在同一週、同一月或同一年買了不只一次。舊版修改起始日後會重買。
  SELECT 6, '定期定額同一期買兩次', '待確認', user_id, max(symbol), max(date), string_agg(id, ' ' ORDER BY period_start_date),
         count(*) || ' 次：' || string_agg(period_start_date, '、' ORDER BY period_start_date), '1 次'
    FROM periods WHERE every <> 'daily' GROUP BY user_id, recurring_plan_id, period HAVING count(*) > 1

  UNION ALL -- 7. 用了別天的價格：同一次補執行，好幾期的日期不同、價格卻完全相同。
  SELECT 7, '定期定額每期價格都相同', '待確認', user_id, max(symbol), min(date), string_agg(id, ' ' ORDER BY date), trim_scale(price)::text, '各自當天的收盤價'
    FROM planned WHERE price > 0 GROUP BY user_id, recurring_plan_id, created_at, price HAVING count(DISTINCT date) > 1

  UNION ALL -- 8. 上櫃股票的舊錯誤：用了當月最後一天的收盤價。
  SELECT 8, '定期定額用了月底的價格', '待確認', p.user_id, p.symbol, p.date, p.id, trim_scale(p.price)::text, p.date || ' 的收盤價'
    FROM planned p JOIN stock_month_close_prices m ON m.symbol = p.symbol AND m.year_month = substr(p.date, 1, 7) AND m.close_price = p.price AND m.close_date <> p.date AND m.close_date <> ''
   WHERE NOT p.us

  UNION ALL -- 9. 債券 ETF 在停徵期間賣出卻有證交稅。結尾是 B 與外幣加掛的 C；主動式的 D 從 2027 年起。
  -- 類型不是 ETF 的（例如手動改成股票）程式不會免稅，要先把類型改回 ETF，所以列為待確認。
  SELECT 9, '債券 ETF 多算證交稅', CASE WHEN kind = 'etf' AND COALESCE(tax_auto_calculated, 1) = 1 THEN '確定' ELSE '待確認' END,
         user_id, symbol, date, id, trim_scale(tax)::text, '0'
    FROM trades WHERE type = 'sell' AND NOT us AND tax > 0 AND symbol ~ '^00[0-9]{2,4}[BCD]$'
     AND date BETWEEN CASE WHEN symbol LIKE '%D' THEN '2027-01-01' ELSE '2017-01-01' END AND '2036-12-31'

  UNION ALL -- 10. 台股買賣沒有手續費，每位使用者一列。舊版匯入時手續費留白會存成 0；有些券商或活動真的免收。
  SELECT 10, '台股交易沒有手續費', '待確認', user_id, '', min(date), '', count(*) || ' 筆', '依券商對帳單'
    FROM trades WHERE NOT us AND price > 0 AND COALESCE(fee, 0) = 0 AND COALESCE(linked_dividend_id, '') = '' GROUP BY user_id

  UNION ALL -- 11. 一般交易的台幣金額是 0。金額是台幣時畫面已經自動改用金額；外幣而且和原幣金額相同時，金額本身就是原幣，要重新換算。
  SELECT 11, CASE WHEN upper(COALESCE(currency, 'TWD')) <> 'TWD' AND original_amount = amount THEN '外幣金額沒有換算成台幣' ELSE '台幣金額是 0' END,
         CASE WHEN upper(COALESCE(currency, 'TWD')) <> 'TWD' AND original_amount = amount THEN '待確認' ELSE '確定' END,
         user_id, COALESCE(currency, 'TWD'), date, id, '金額 ' || trim_scale(amount) || '、台幣金額 ' || trim_scale(COALESCE(twd_amount, 0)),
         CASE WHEN upper(COALESCE(currency, 'TWD')) <> 'TWD' AND original_amount = amount AND fx_rate ~ '^[0-9]+\.?[0-9]*$' THEN trim_scale(round(amount * fx_rate::numeric))::text ELSE trim_scale(amount)::text END
    FROM transactions WHERE user_id IN (SELECT id FROM people) AND amount > 0
     AND (COALESCE(twd_amount, 0) = 0 OR upper(COALESCE(currency, 'TWD')) <> 'TWD' AND original_amount = amount AND COALESCE(fx_rate, '1') !~ '^1(\.0*)?$')

  UNION ALL -- 12. 固定收支同一期入帳兩次，原因和第 6 項相同。
  SELECT 12, '固定收支同一期入帳兩次', '待確認', user_id, '', max(date), string_agg(id, ' ' ORDER BY scheduled_date),
         count(*) || ' 次：' || string_agg(scheduled_date, '、' ORDER BY scheduled_date), '1 次'
    FROM posted GROUP BY user_id, source_recurring_id, period HAVING count(*) > 1

  UNION ALL -- 13. 單價 0、也對不到股利紀錄的買進：贈股、抽獎，或股利紀錄已經不在的配股。可以直接修改或刪除。
  SELECT 13, '單價 0 但對不到股利紀錄', '待確認', user_id, symbol, date, id, trim_scale(shares)::text || ' 股', '贈股可以保留，配股請改記成股利紀錄'
    FROM trades st WHERE type = 'buy' AND price = 0 AND NOT EXISTS (
      SELECT 1 FROM stock_dividends sd WHERE sd.user_id = st.user_id AND (sd.id = st.linked_dividend_id
        OR COALESCE(st.linked_dividend_id, '') = '' AND sd.stock_id = st.stock_id AND sd.date = st.date AND sd.stock_dividend_shares > 0 AND ABS(sd.stock_dividend_shares - st.shares) < 0.001
          AND NOT EXISTS (SELECT 1 FROM stock_transactions own WHERE own.user_id = sd.user_id AND own.linked_dividend_id = sd.id AND own.type = 'buy' AND own.price = 0)))
)
SELECT check_name AS "檢查", certainty AS "把握", user_id AS "使用者", symbol AS "股票或幣別", date AS "日期", id AS "紀錄識別碼", current_value AS "目前", right_value AS "應該是"
  FROM found ORDER BY user_id, sort, symbol, date, id;

COMMIT;
