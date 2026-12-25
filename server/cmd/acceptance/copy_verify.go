package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"maps"
	"mime/multipart"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
)

// touched 是讀取資料時本來就會更新的資料表：最近使用時間、稽核，以及執行個體的回報時間。
var touched = append([]string{
	"login_sessions", "login_audit_logs", "login_attempt_logs", "api_tokens", "mcp_credentials", "mcp_oauth_tokens", "mcp_oauth_connections",
	"data_operation_audit_log", "ledger_audit_log", "financial_ledgers", "ledger_members",
}, startupTables...)

// checkQuiet 確認比較期間沒有任何自動工作：交易、入帳、寄送與備份的紀錄都沒有改變。
func (r *copyRun) checkQuiet() {
	for _, s := range []*site{r.old, r.new} {
		r.check(s.running(), "%s 在比較期間自己停止了", s.label)
		now := r.pg.contents(s.db)
		var changed []string
		for _, table := range slices.Sorted(maps.Keys(r.base[s.db])) {
			if !slices.Contains(touched, table) && now[table] != r.base[s.db][table] {
				changed = append(changed, table)
			}
		}
		if len(changed) > 0 {
			r.report.problem("自動工作", fmt.Sprintf("%s 在只有讀取的期間改變了：%s", s.label, strings.Join(changed, "、")))
			continue
		}
		r.report.pass("自動工作", fmt.Sprintf("%s 在比較期間沒有入帳、寄信、推播、投遞 Webhook 或備份", s.label))
	}
	for line := range strings.Lines(r.new.logs()) {
		var entry struct {
			Level string `json:"level"`
			Msg   string `json:"msg"`
			Event string `json:"event"`
		}
		if json.Unmarshal([]byte(line), &entry) == nil && entry.Level == "ERROR" {
			r.report.note("v7 的紀錄有錯誤：%s %s", entry.Msg, entry.Event)
		}
	}
}

// checkRoundTrip 用畫面上的功能完整備份 v7，再還原到一套全新的 v7，逐表比較。
func (r *copyRun) checkRoundTrip() {
	i := slices.IndexFunc(r.people, func(p *person) bool { return p.active && p.super })
	if i < 0 {
		r.report.problem("備份與還原", "沒有啟用中的超級管理員，無法備份")
		return
	}
	phrase := "acceptance-" + random(12)
	body, err := json.Marshal(fields{"passphrase": phrase})
	r.must(err, "產生請求")
	// 演練到這裡通常已經超過五分鐘，匯出前要像剛登入一樣，否則會先被要求確認身分。
	r.exec(dbNew, "UPDATE login_sessions SET login_at = $1 WHERE token_hash = $2", time.Now().UnixMilli(), auth.HashToken(r.people[i].session))
	want := r.pg.contents(dbNew)
	archive := r.new.mustSend("POST", "/api/database/export", r.people[i], 200, body)
	r.check(bytes.HasPrefix(archive, []byte("APB1")), "v7 匯出的備份格式不對")

	const empty = "assetpilot_empty"
	r.pg.query("postgres", "CREATE DATABASE "+empty)
	keep := r.origin
	r.origin = origin // 全新的網站用測試網址完成首次設定
	fresh := r.startSite("app-empty", r.image, empty, r.fileVolumes("app-empty", "APP_URL"))
	r.origin = keep
	fresh.login(fresh.setup())
	var form bytes.Buffer
	w := multipart.NewWriter(&form)
	r.must(w.WriteField("passphrase", phrase), "產生表單")
	part, err := w.CreateFormFile("file", "acceptance.apb")
	r.must(err, "產生表單")
	_, _ = part.Write(archive)
	r.must(w.Close(), "產生表單")
	status, _, _, err := fresh.app.send("POST", "/api/database/import", w.FormDataContentType(), &form)
	r.must(err, "還原")
	if status != 200 {
		r.report.problem("備份與還原", fmt.Sprintf("v7 無法還原自己的備份，得到 %d", status))
		return
	}
	got := r.pg.contents(empty)
	tables, rows := 0, 0
	var different []string
	for _, table := range slices.Sorted(maps.Keys(want)) {
		if slices.Contains([]string{"data_operation_audit_log", "login_sessions", "keyring_rotation_instances"}, table) || strings.HasPrefix(table, "assetpilot_migration_") {
			continue // 匯出與還原本身會留下稽核。升級程式的紀錄不屬於資料，備份不包含它
		}
		if got[table] != want[table] {
			different = append(different, table)
		}
		var n int
		_, _ = fmt.Sscan(want[table], &n)
		tables, rows = tables+1, rows+n
	}
	if len(different) > 0 {
		r.report.problem("備份與還原", "還原後內容不同的資料表："+strings.Join(different, "、"))
	} else {
		r.report.pass("備份與還原", fmt.Sprintf("v7 完整備份後還原到空的資料庫，%d 張資料表、%d 筆資料逐表相同（備份檔 %d KB）", tables, rows, len(archive)>>10))
	}
	fresh.stop()
}

// checkSwitch 在 v7 用過的資料庫換回 v6，讀寫之後再換回 v7。每一步都和一直使用 v6 的那一份比較。
func (r *copyRun) checkSwitch() {
	who, today := r.active(), time.Now().UTC().Format(time.DateOnly)
	tx := fields{"type": "expense", "date": today, "note": "acceptance"}
	// 從 SQLite 搬來的資料庫，交易一定要有帳戶，v6 沒有指定時會失敗。
	var accounts []struct {
		ID       string `json:"id"`
		Currency string `json:"currency"`
	}
	r.must(json.Unmarshal(r.new.mustSend("GET", "/api/accounts", who, 200, nil), &accounts), "解析帳戶")
	for _, a := range accounts {
		if a.Currency == "TWD" {
			tx["accountId"] = a.ID
			break
		}
	}
	add := func(s *site, amount int) string {
		tx["amount"] = amount
		body, err := json.Marshal(tx)
		r.must(err, "產生請求")
		var out struct {
			ID string `json:"id"`
		}
		r.check(json.Unmarshal(s.mustSend("POST", "/api/transactions", who, 201, body), &out) == nil && out.ID != "", "%s 新增交易沒有回傳編號", s.label)
		return out.ID
	}
	// remove 確認看得到另一個版本新增的交易，再刪除它，數字就會回到原本的樣子。
	remove := func(s *site, id string) {
		s.mustSend("GET", "/api/transactions/"+id, who, 200, nil)
		s.mustSend("DELETE", "/api/transactions/"+id, who, 200, nil)
	}
	checks := []question{ask("換版", "帳戶清單", "/api/accounts"), ask("換版", "持股清單", "/api/stocks"), ask("換版", "交易清單", "/api/transactions?limit=100")}
	each := func(do func(p *person, l ledgerRef, q question)) {
		for _, p := range r.people {
			for _, l := range p.ledgers {
				for _, q := range checks {
					if p.active {
						do(p, l, q)
					}
				}
			}
		}
	}
	// answers 記下換版以前看到的內容，換回來之後要完全相同。
	answers := func(s *site) map[string]any {
		out := map[string]any{}
		each(func(p *person, l ledgerRef, q question) {
			resp, err := s.get(q.path, p, l.id)
			r.must(err, "讀取"+q.label)
			r.check(resp.status == 200, "%s 讀取%s得到 %d", s.label, q.label, resp.status)
			value, err := decode("json", resp.body)
			r.must(err, "解析"+q.label)
			out[fmt.Sprintf("使用者 %d %s的%s", p.n, l.label(), q.label)] = value
		})
		return out
	}
	same := func(when string, want, got map[string]any) {
		var bad []string
		for _, name := range sortedKeys(want, strings.Compare) {
			if found := slices.DeleteFunc(differences("", want[name], got[name]), momentary); len(found) > 0 {
				bad = append(bad, fmt.Sprintf("%s（%s，%s）", name, found[0].field, found[0].what))
			}
		}
		if len(bad) > 0 {
			r.report.problem("換版", fmt.Sprintf("%s，這些內容和原本的不同：%s", when, strings.Join(bad, "、")))
		}
	}
	before := answers(r.new)
	first := add(r.new, 101)
	r.new.stop()
	back := r.startSite("app-back", r.v6, dbNew, r.new.files)
	back.ready()
	remove(back, first)
	if r.fault == "" { // 演練放進去的錯誤還在，和一直使用 v6 的副本一定不同
		same("換回 v6 之後", answers(r.old), answers(back))
	}
	second := add(back, 102)
	back.stop()
	r.new.start()
	r.new.ready()
	remove(r.new, second)
	same("再換回 v7 之後", before, answers(r.new))
	r.report.pass("換版", "v7 用過的資料庫換回 v6 可以讀取、新增與刪除，再換回 v7 也一樣。兩邊新增的交易對方都看得到")
}

// injectFault 在 v7 的副本放進錯誤，只給演練使用，證明工具抓得到。
func (r *copyRun) injectFault() {
	const pick = "(SELECT id FROM transactions WHERE type = 'expense' AND currency = 'TWD' AND account_id <> '' AND coalesce(linked_id, '') = '' AND date > to_char(now() - interval '300 days', 'YYYY-MM-DD') ORDER BY id LIMIT 1)"
	sql := map[string]string{
		"amount": "UPDATE transactions SET amount = amount + 1 WHERE id = " + pick,
		"row":    "DELETE FROM transactions WHERE id = " + pick,
		"shares": "UPDATE stock_transactions SET shares = shares + 1 WHERE id = (SELECT id FROM stock_transactions WHERE type = 'buy' ORDER BY date, id LIMIT 1)",
	}[r.fault]
	if sql != "" {
		r.pg.query(dbNew, sql)
	}
}
