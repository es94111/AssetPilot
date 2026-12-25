package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

// question 是一個要比較的讀取。
type question struct {
	section, label, path string
	kind                 string // json、csv、xlsx 或 zip
	personal             bool   // 只看登入者自己，不隨帳本改變
}

func ask(section, label, path string) question {
	return question{section: section, label: label, path: path, kind: "json"}
}

func own(section, label, path string) question {
	return question{section: section, label: label, path: path, kind: "json", personal: true}
}

func file(label, path, kind string) question {
	return question{section: "匯出檔", label: label, path: path, kind: kind}
}

// questions 列出一個帳本要比較的全部內容。
func (r *copyRun) questions(p *person, l ledgerRef) []question {
	now := time.Now().UTC().Add(8 * time.Hour)
	first := time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, time.UTC)
	from, today := first.AddDate(0, 1-r.months, 0).Format(time.DateOnly), now.Format(time.DateOnly)
	list := []question{
		ask("帳戶與餘額", "帳戶清單", "/api/accounts"),
		ask("總資產", "儀表板", "/api/dashboard"),
		ask("持股與成本", "持股清單", "/api/stocks"),
		ask("持股與成本", "股票交易", "/api/stock-transactions?page=1&pageSize=9999"),
		ask("持股與成本", "定期定額", "/api/stock-recurring"),
		ask("持股與成本", "費率設定", "/api/stock-settings"),
		ask("已實現與未實現損益", "已實現損益明細", "/api/stock-realized"),
		ask("已實現與未實現損益", "已實現損益合計", "/api/stock-realized-pl"),
		ask("已實現與未實現損益", "投資績效", "/api/stock-performance?from="+from+"&to="+today),
		ask("股利", "股利清單", "/api/stock-dividends?page=1&pageSize=9999"),
		ask("儲蓄目標", "儲蓄目標", "/api/goals"),
		ask("固定收支", "固定收支清單", "/api/recurring"),
		ask("固定收支", "建議的固定收支", "/api/recurring/suggestions"),
		ask("信用卡還款", "還款計畫", "/api/repayment-plans"),
		ask("分類、標籤與統計", "分類", "/api/categories"),
		ask("分類、標籤與統計", "標籤", "/api/tags"),
		ask("分類、標籤與統計", "標籤統計", "/api/tags/stats"),
		ask("匯率與發票", "匯率", "/api/exchange-rates"),
		ask("匯率與發票", "對帳紀錄", "/api/reconciliation/sessions"),
		ask("月報表", "整段期間的支出", "/api/reports?type=expense&from="+from+"&to="+today),
		ask("月報表", "整段期間的收入", "/api/reports?type=income&from="+from+"&to="+today),
		file("帳戶 CSV", "/api/accounts/export?format=csv", "csv"), file("帳戶 Excel", "/api/accounts/export?format=xlsx", "xlsx"),
		file("分類 CSV", "/api/categories/export?format=csv", "csv"), file("分類 Excel", "/api/categories/export?format=xlsx", "xlsx"),
		file("交易 CSV", "/api/transactions/export?format=csv", "csv"), file("交易 Excel", "/api/transactions/export?format=xlsx", "xlsx"),
		file("股票交易 CSV", "/api/stock-transactions/export?format=csv", "csv"), file("股票交易 Excel", "/api/stock-transactions/export?format=xlsx", "xlsx"),
		file("股利 CSV", "/api/stock-dividends/export?format=csv", "csv"), file("股利 Excel", "/api/stock-dividends/export?format=xlsx", "xlsx"),
	}
	if !l.shared || l.role == "owner" {
		list = append(list, file("個人資料包", "/api/account/data-bundle", "zip"))
	}
	for i := range r.months {
		at := first.AddDate(0, -i, 0)
		month, last := at.Format("2006-01"), at.AddDate(0, 1, -1).Format(time.DateOnly)
		start := at.Format(time.DateOnly)
		list = append(list,
			ask("總資產", "儀表板 "+month, "/api/dashboard?yearMonth="+month),
			ask("月報表", "支出 "+month, "/api/reports?type=expense&from="+start+"&to="+last),
			ask("月報表", "收入 "+month, "/api/reports?type=income&from="+start+"&to="+last),
			ask("預算", "預算 "+month, "/api/budgets?yearMonth="+month),
			ask("行事曆", "行事曆 "+month, "/api/calendar?view=month&date="+start))
	}
	list = append(list, ask("行事曆", "行事曆下個月", "/api/calendar?view=month&date="+first.AddDate(0, 1, 0).Format(time.DateOnly)))
	list = append(list, r.details(l)...)
	if l.shared {
		return append(list,
			own("共用帳本", "成員", "/api/ledgers/"+l.id+"/members"),
			own("共用帳本", "邀請", "/api/ledgers/"+l.id+"/invitations"),
			own("共用帳本", "操作紀錄", "/api/ledgers/"+l.id+"/audit?limit=100"))
	}
	return append(list,
		ask("匯率與發票", "發票", "/api/invoices"), own("匯率與發票", "發票設定", "/api/invoices/settings"),
		own("共用帳本", "帳本清單", "/api/ledgers"), own("帳號與設定", "登入者資料", "/api/auth/me"), own("帳號與設定", "預設幣別", "/api/user/settings/default-currency"),
		own("帳號與設定", "常用幣別", "/api/user/settings/pinned-currencies"), own("帳號與設定", "儀表板版面", "/api/user/settings/dashboard"),
		own("帳號與設定", "API Token 清單", "/api/user/api-tokens"), own("帳號與設定", "MCP 憑證清單", "/api/user/mcp-credentials"), own("帳號與設定", "AI 工具清單", "/api/user/mcp-oauth-connections"),
		own("帳號與設定", "Webhook 清單", "/api/user/webhooks"), own("帳號與設定", "報表排程", "/api/user/report-schedules"), own("帳號與設定", "Passkey 清單", "/api/account/passkeys"),
		own("帳號與設定", "推播設定", "/api/push/preferences"))
}

// details 是每個帳戶與項目的詳細頁，以及全部的交易。
func (r *copyRun) details(l ledgerRef) []question {
	type row struct{ ID string }
	var list []question
	each := func(table, where, section, label, path string, suffix ...string) {
		for i, x := range collect[row](r, dbOld, "SELECT id FROM "+table+" WHERE user_id = $1 "+where+" ORDER BY id", l.owner) {
			for _, s := range suffix {
				list = append(list, ask(section, fmt.Sprintf("%s第 %d 項", label, i+1), path+x.ID+s))
			}
		}
	}
	each("accounts", "", "帳戶與餘額", "帳戶", "/api/accounts/", "")
	each("accounts", "AND coalesce(statement_closing_day, 0) > 0", "信用卡還款", "帳單週期", "/api/accounts/", "/cycles")
	each("accounts", "AND category <> 'credit_card' AND account_type <> 'credit_card'", "信用卡還款", "可還款的卡片", "/api/accounts/", "/repayment-cards")
	each("credit_card_repayment_summaries", "", "信用卡還款", "還款紀錄", "/api/credit-card-repayment-summaries/", "")
	each("repayment_plans", "", "信用卡還款", "還款計畫", "/api/repayment-plans/", "")
	each("savings_goals", "", "儲蓄目標", "儲蓄目標", "/api/goals/", "")
	const size = 500
	var total int
	r.must(r.db(dbOld).Pool.QueryRow(r.ctx, "SELECT count(*) FROM transactions WHERE user_id = $1", l.owner).Scan(&total), "讀取副本")
	for page := 1; page == 1 || (page-1)*size < total; page++ {
		list = append(list, ask("交易", fmt.Sprintf("交易清單第 %d 頁", page), fmt.Sprintf("/api/transactions?limit=%d&page=%d", size, page)))
	}
	return list
}

// comparePeople 以每位使用者的身分讀取每一個帳本，比較兩個版本的回應。
func (r *copyRun) comparePeople() {
	spec, err := os.ReadFile("../asset_openapi.yaml") // 在 server 底下執行
	if err != nil {
		spec, err = os.ReadFile("asset_openapi.yaml")
	}
	if err == nil {
		learnFields(spec)
	} else {
		r.report.note("找不到 asset_openapi.yaml，無法判斷哪些欄位名稱是固定的")
		knownName["-"] = true // 全部不顯示
	}
	for _, p := range r.people {
		if !p.active {
			r.compare(p, p.ledgers[0], own("帳號與設定", "停用的帳號不能登入", "/api/accounts"))
			continue
		}
		for _, l := range p.ledgers {
			started := time.Now()
			list := r.questions(p, l)
			var wg sync.WaitGroup
			slots := make(chan struct{}, 4)
			for _, q := range list {
				wg.Go(func() {
					slots <- struct{}{}
					defer func() { <-slots }()
					r.compare(p, l, q)
				})
			}
			wg.Wait()
			r.check(r.ctx.Err() == nil, "已中斷")
			r.step("使用者 %d 的%s：%d 個讀取，%.0f 秒", p.n, l.label(), len(list), time.Since(started).Seconds())
		}
	}
}

func (r *copyRun) compare(p *person, l ledgerRef, q question) {
	ledger := l.id
	if q.personal {
		ledger = ""
	}
	found, unsure := r.differ(r.old, r.new, p, ledger, q)
	if len(found) > 0 || unsure != "" {
		// 再讀一次。只出現一次的差異來自當下的時間，不是版本不同。
		if again, still := r.differ(r.old, r.new, p, ledger, q); len(again) == 0 && still == "" {
			r.report.unstable(q)
			found, unsure = nil, ""
		}
	}
	r.report.count(q, len(found) == 0 && unsure == "")
	if unsure != "" {
		r.report.difference(finding{user: p.n, ledger: l.label(), question: q, delta: delta{what: unsure}})
	}
	if len(found) == 0 {
		return
	}
	intended := map[string]bool{}
	if r.ref != nil {
		// 已修正的 Node 和 v7 相同的欄位，就是修正造成的差異。
		rest, still := r.differ(r.ref, r.new, p, ledger, q)
		remaining := map[string]bool{}
		for _, d := range rest {
			remaining[d.field] = true
		}
		for _, d := range found {
			intended[d.field] = still == "" && !remaining[d.field]
		}
	}
	for _, d := range found {
		f := finding{user: p.n, ledger: l.label(), question: q, delta: d}
		if intended[d.field] {
			f.known = "已知的修正：套用修正的 Node 版也得到相同的結果"
		} else {
			f.known = deliberate(q, d)
			switch {
			case f.known != "" || d.what != "數字不同":
			case r.foreignCents(p, ledger, q, d):
				f.known = "刻意的差異：外幣帳戶的餘額保留兩位小數，取整後和 v6 相同"
			case r.cardConversion(p, ledger, q, d):
				f.known = "刻意的差異：台幣卡的外幣消費改用台幣計算，差額和那一期外幣消費的換算完全相同"
			case r.dividendRounding(p, ledger, l.owner, q, d):
				f.known = "刻意的差異：已領股利每一筆先換成整數台幣再加總，和逐筆計算的結果完全相同"
			}
		}
		r.report.difference(f)
	}
}

// differ 送出同一個讀取。狀態碼或格式不同時只回傳說明。
func (r *copyRun) differ(x, y *site, p *person, ledger string, q question) (found []delta, unsure string) {
	var a, b reply
	var err1, err2 error
	var wg sync.WaitGroup
	wg.Go(func() { a, err1 = x.get(q.path, p, ledger) })
	wg.Go(func() { b, err2 = y.get(q.path, p, ledger) })
	wg.Wait()
	if err1 != nil || err2 != nil {
		return nil, "沒有收到完整的回應"
	}
	if a.status != b.status {
		return nil, fmt.Sprintf("狀態碼 %d → %d", a.status, b.status)
	}
	r.check(a.status != 429, "讀取次數超過上限，結果不能相信")
	if a.status != 200 && p.active {
		r.report.refuse(q, a.status) // 兩邊都拒絕，沒有比到內容
	}
	if media(a) != media(b) {
		return nil, "內容類型不同"
	}
	if bytes.Equal(a.body, b.body) {
		return nil, ""
	}
	kind := q.kind
	if a.status != 200 {
		kind = "json"
	}
	left, err1 := decode(kind, a.body)
	right, err2 := decode(kind, b.body)
	if err1 != nil || err2 != nil {
		return nil, "內容無法解析"
	}
	return slices.DeleteFunc(differences("", left, right), momentary), ""
}

var (
	cyclesPath   = regexp.MustCompile(`^/api/accounts/([^/]+)/cycles$`)
	cyclesField  = regexp.MustCompile(`^/cycles\[(\d+)\]/`)
	accountCycle = regexp.MustCompile(`^\[(\d+)\]/(cycleSpending|lastCycleSpending)$`)
	accountPath  = regexp.MustCompile(`^/api/accounts/[^/]+$`)
)

// amounts 是一個數字差異的前後兩個值。
func amounts(d delta) (before, after float64, ok bool) {
	before, err1 := strconv.ParseFloat(d.old, 64)
	after, err2 := strconv.ParseFloat(d.new, 64)
	return before, after, err1 == nil && err2 == nil
}

// foreignCents 確認單一帳戶的餘額只是多了小數，而且是外幣帳戶。台幣帳戶仍然要是整數。
func (r *copyRun) foreignCents(p *person, ledger string, q question, d delta) bool {
	before, after, ok := amounts(d)
	if !ok || d.field != "/currentBalance" || !accountPath.MatchString(q.path) || math.Abs(after-before) > 0.5 || before != math.Trunc(before) {
		return false
	}
	resp, err := r.new.get(q.path, p, ledger)
	r.must(err, "讀取"+q.label)
	var body struct {
		Currency string `json:"currency"`
	}
	return json.Unmarshal(resp.body, &body) == nil && body.Currency != "" && body.Currency != "TWD"
}

// cardAndCycle 找出這個差異是哪一張卡的第幾期，0 是這一期。
func (r *copyRun) cardAndCycle(p *person, ledger string, q question, d delta) (card string, cycle int) {
	if path, field := cyclesPath.FindStringSubmatch(q.path), cyclesField.FindStringSubmatch(d.field); path != nil && field != nil {
		n, _ := strconv.Atoi(field[1])
		return path[1], n - 1 // 報告的編號從 1 開始
	}
	field := accountCycle.FindStringSubmatch(d.field)
	if q.path != "/api/accounts" || field == nil {
		return "", -1
	}
	resp, err := r.old.get(q.path, p, ledger)
	r.must(err, "讀取"+q.label)
	var list []struct {
		ID string `json:"id"`
	}
	n, _ := strconv.Atoi(field[1])
	if json.Unmarshal(resp.body, &list) != nil || n < 1 || n > len(list) {
		return "", -1
	}
	if field[2] == "lastCycleSpending" {
		return list[n-1].ID, 1
	}
	return list[n-1].ID, 0
}

// cardConversion 確認帳單週期的差額來自外幣消費的換算：v6 把原幣金額直接當成台幣加總，台幣卡刷 100 美元會算成 100 元。
// 差額要剛好等於那一期外幣消費的台幣金額減原幣金額，對不上就仍然是錯誤。
func (r *copyRun) cardConversion(p *person, ledger string, q question, d delta) bool {
	card, at := r.cardAndCycle(p, ledger, q, d)
	before, after, ok := amounts(d)
	if card == "" || at < 0 || !ok {
		return false
	}
	resp, err := r.new.get("/api/accounts/"+card+"/cycles", p, ledger)
	r.must(err, "讀取帳單週期")
	var body struct {
		Currency string `json:"currency"`
		Cycles   []struct {
			Start string `json:"start"`
			End   string `json:"end"`
		} `json:"cycles"`
	}
	if json.Unmarshal(resp.body, &body) != nil || body.Currency != "TWD" || at >= len(body.Cycles) {
		return false
	}
	type gap struct{ Sum float64 }
	foreign := collect[gap](r, dbNew, `SELECT COALESCE(SUM(amount - original_amount), 0)::float8 FROM transactions
		WHERE account_id = $1 AND type = 'expense' AND date >= $2 AND date <= $3 AND original_amount > 0 AND upper(COALESCE(NULLIF(currency, ''), 'TWD')) <> 'TWD'`,
		card, body.Cycles[at].Start, body.Cycles[at].End)[0].Sum
	return foreign != 0 && math.Abs(after-before-foreign) < 0.011
}

var dividendField = regexp.MustCompile(`^/(portfolioSummary|stocks\[(\d+)\])/totalDividendTwd$`)

// dividendRounding 用資料庫逐筆重算已領股利：每一筆先換成整數台幣，日期到今天為止。
func (r *copyRun) dividendRounding(p *person, ledger, owner string, q question, d delta) bool {
	field := dividendField.FindStringSubmatch(d.field)
	if q.path != "/api/stocks" || field == nil {
		return false
	}
	stock := ""
	if field[2] != "" {
		resp, err := r.old.get(q.path, p, ledger) // 報告的編號照 v6 的順序
		r.must(err, "讀取"+q.label)
		var body struct {
			Stocks []struct {
				ID string `json:"id"`
			} `json:"stocks"`
		}
		at, _ := strconv.Atoi(field[2])
		if json.Unmarshal(resp.body, &body) != nil || at < 1 || at > len(body.Stocks) {
			return false
		}
		stock = body.Stocks[at-1].ID
	}
	type total struct{ Sum float64 }
	want := collect[total](r, dbNew, `SELECT COALESCE(SUM(round((d.cash_dividend * CASE WHEN s.market = 'US' THEN COALESCE(NULLIF(x.rate_to_twd, '')::numeric, 31.5) ELSE 1 END)::numeric)), 0)::float8
		FROM stock_dividends d JOIN stocks s ON s.id = d.stock_id AND s.user_id = d.user_id LEFT JOIN exchange_rates x ON x.user_id = d.user_id AND x.currency = 'USD'
		WHERE d.user_id = $1 AND ($2 = '' OR d.stock_id = $2) AND d.date <= to_char(now() AT TIME ZONE 'Asia/Taipei', 'YYYY-MM-DD')`, owner, stock)[0].Sum
	after, err := strconv.ParseFloat(d.new, 64)
	return err == nil && after == want
}

// momentary 是回應裡記錄當下時間或背景工作狀態的欄位。
func momentary(d delta) bool {
	return d.field == "/dataStatus/generatedAt" || d.field == "/portfolioSummary/dayChangePending" && d.what != "v7 多了這個欄位" || d.field == "/snapshotAt" && d.what == "文字不同"
}

func media(r reply) string {
	kind, _, _ := strings.Cut(r.header.Get("Content-Type"), ";")
	return kind
}

const newInV8 = "刻意的差異：v8 的新介面要用的欄位，舊的 App 不會讀"

// deliberates 是交接文件第 4 節列出、讀取時看得到的刻意差異。只寫確認過的欄位，其他一律當成真正的差異。
var deliberates = []struct {
	path, field *regexp.Regexp
	what, why   string
}{
	{regexp.MustCompile(`^/api/ledgers$`), regexp.MustCompile(`^\[\d+\]/timezone$`), "v7 多了這個欄位", "刻意的差異：帳本清單多附上時區，網頁改由 API 取得（7.1）"},
	{regexp.MustCompile(`^/api/stock-(dividends|transactions)\?`), regexp.MustCompile(`^/data$`), "同一天的順序不同", "不是差異：v6 對同一天的紀錄本來就沒有固定的先後，內容都相同"},
	{regexp.MustCompile(`^/api/account/data-bundle`), regexp.MustCompile(`^/data/[a-z_]+\.json$`), "順序不同", "不是差異：資料包裡的資料列本來就沒有固定的先後，內容都相同"},
	{regexp.MustCompile(`^/api/stocks$`), regexp.MustCompile(`^/portfolioSummary/(dayChangeTwd|dayChangePercent|dayChangeComplete|dayDate|dayChangePending|bookProfitTwd|realizedTwd|totalReturnTwd)$`), "v7 多了這個欄位", newInV8},
	{regexp.MustCompile(`^/api/stocks$`), regexp.MustCompile(`^/stocks\[\d+\]/(previousClose|quoteDate|dayChange|dayChangePercent|dayGainTwd|fxRateMissing|realizedPLTwd)$`), "v7 多了這個欄位", newInV8},
	{regexp.MustCompile(`^/api/invoices$`), regexp.MustCompile(`^/(counts/pending|invoices\[\d+\]/ignored)$`), "v7 多了這個欄位", newInV8},
	{regexp.MustCompile(`^/api/recurring$`), regexp.MustCompile(`^\[\d+\]/originalAmount$`), "v7 多了這個欄位", newInV8},
	{regexp.MustCompile(`^/api/goals(/[^/]+)?$`), regexp.MustCompile(`(^|/)savedAtStart$`), "v7 多了這個欄位", newInV8},
	{regexp.MustCompile(`^/api/categories$`), regexp.MustCompile(`^$`), "順序不同", "不是差異：順位相同的分類 v6 沒有固定的先後，v8 照名稱排，內容都相同"},
	{regexp.MustCompile(`^/api/budgets`), regexp.MustCompile(`(amount|percentage)$`), "型別不同（空值 → 數字）", "刻意的差異：無法計算的預算金額顯示 0，v6 是空白（17 號）"},
}

func deliberate(q question, d delta) string {
	for _, k := range deliberates {
		if k.path.MatchString(q.path) && k.field.MatchString(d.field) && d.what == k.what {
			return k.why
		}
	}
	return ""
}
