package main

import (
	"encoding/csv"
	"fmt"
	"os"
	"os/exec"
	"slices"
	"strconv"
	"strings"
)

// 升級前要先處理的事。這裡只讀資料，只回報數字，不列出信箱、名稱或識別碼。

// signInSQL 找出升級後無法登入的帳號：啟用中、沒有連結 Google，也沒有 Passkey。
// Apple 登入在 v7 關閉，只有 Apple 的帳號也算在內。
const signInSQL = `WITH people AS (
	SELECT u.*, row_number() OVER (ORDER BY u.created_at, u.id) AS n FROM users u
), bare AS (
	SELECT u.id, u.n, coalesce(u.is_admin, 0) = 1 AS admin FROM people u
	WHERE coalesce(u.is_active, 1) = 1 AND coalesce(u.google_id, '') = '' AND NOT EXISTS (SELECT 1 FROM passkey_credentials p WHERE p.user_id = u.id)
) SELECT coalesce(string_agg(n::text, '、' ORDER BY n), ''),
	count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM login_audit_logs l WHERE l.user_id = bare.id)
		AND NOT EXISTS (SELECT 1 FROM transactions t WHERE t.user_id = bare.id)),
	count(*), count(*) FILTER (WHERE admin),
	count(*) FILTER (WHERE EXISTS (SELECT 1 FROM account_recovery_codes c WHERE c.user_id = bare.id AND coalesce(c.used_at, 0) = 0 AND coalesce(c.revoked_at, 0) = 0))
	FROM bare`

func (r *copyRun) checkSignIn() {
	// v6 的 App 在登入前拿不到檢查碼，所以這項檢查從來沒有真正執行過。登入安全的修正整合之後才會開始。
	if v := strings.ToLower(strings.TrimSpace(r.values["PLAY_INTEGRITY_ENFORCE"])); slices.Contains([]string{"1", "true", "yes", "on"}, v) {
		r.report.prepare("設定檔的 PLAY_INTEGRITY_ENFORCE 是開啟的。v6 其實沒有檢查到任何 Android 裝置，升級後會第一次真正執行，沒有通過的人不能用 Google 登入。\n" +
			"  - 先改成 false 再升級，觀察紀錄確認真正的手機都會通過，再打開。")
	}
	type row struct {
		Who                              string
		Unused, All, Admins, Recoverable int
	}
	n := collect[row](r, dbOld, signInSQL)[0]
	if n.All == 0 {
		r.report.pass("登入方式", "每個啟用中的帳號都有 Google 或 Passkey，升級後都能登入")
		return
	}
	r.report.prepare("沒有 Google 也沒有 Passkey 的啟用帳號有 %d 個（使用者 %s），其中 %d 個是管理員。升級後只能用這兩種方式登入。\n"+
		"  - 其中 %d 個從來沒有登入過，也沒有交易。沒有要使用的帳號可以停用，不影響升級。\n"+
		"  - 信箱就是 Google 帳號的人，第一次用 Google 登入時會自動連結，不用先處理。\n"+
		"  - 其他人：%d 個還有沒用過的復原碼，升級後可以用復原碼進來加 Passkey。沒有復原碼的，趁還能登入時到「設定」的帳號安全頁新增 Passkey 或綁定 Google。",
		n.All, n.Who, n.Admins, n.Unused, n.Recoverable)
}

// stuckPlansSQL 找出很久沒有執行的定期定額。每日計畫會遇到連假，容許的期數比較多。
const stuckPlansSQL = `WITH late AS (
	SELECT frequency, (now()::date - left(coalesce(nullif(last_generated, ''), start_date), 10)::date)
		/ CASE frequency WHEN 'daily' THEN 1 WHEN 'weekly' THEN 7 WHEN 'yearly' THEN 366 ELSE 31 END AS periods
	FROM stock_recurring WHERE is_active = 1 AND coalesce(nullif(last_generated, ''), start_date) ~ '^\d{4}-\d{2}-\d{2}'
) SELECT count(*) || '|' || coalesce(max(periods), 0) FROM late WHERE periods > CASE frequency WHEN 'daily' THEN 12 ELSE 3 END`

// checkStuckPlans 回報升級後會一次補買很多期的定期定額。要在 quieten 之前呼叫，它會把排程往後推。
func (r *copyRun) checkStuckPlans() {
	if r.pg.query(dbOld, "SELECT to_regclass('public.stock_recurring') IS NOT NULL") != "t" {
		return
	}
	count, longest, _ := strings.Cut(r.pg.query(dbOld, stuckPlansSQL), "|")
	if count == "0" {
		r.report.pass("定期定額", "沒有很久沒執行的計畫，升級後不會一次補買很多期")
		return
	}
	r.report.prepare("有 %s 個定期定額很久沒有執行，最久的差 %s 期。通常是 v6 一直查不到股價而停住，升級後查得到就會一次補買。\n"+
		"  - 這些期數已經自己記過的，升級前先到網頁把計畫暫停，升級後再恢復，暫停期間的期數不會補買。\n"+
		"  - 沒有記過的不用處理，補上之後帳才會和券商相同。", count, longest)
}

// checkPhotoStorage 回報照片存在哪裡。v6.19.0 的 docker-compose.yml 沒有掛載照片資料夾，
// 重新建立容器時，存在本機的照片會消失。
func (r *copyRun) checkPhotoStorage() {
	type row struct {
		Storage string
		Count   int
	}
	count := map[string]int{}
	for _, s := range collect[row](r, dbOld, "SELECT storage, count(*)::int FROM transaction_attachments GROUP BY storage") {
		count[s.Storage] = s.Count
	}
	local := count["local"]
	others := -local
	for _, n := range count {
		others += n
	}
	if local == 0 {
		r.report.pass("照片位置", fmt.Sprintf("沒有照片存在伺服器本機，%d 張在 S3，更換容器不會遺失", others))
		return
	}
	r.report.prepare("有 %d 張照片存在伺服器本機（另有 %d 張在 S3）。v6.19.0 的 docker-compose.yml 沒有掛載照片資料夾，更換容器前沒有先搬出來就會永久消失。\n"+
		"  - 更換容器以前，先把 /app/uploads/transaction-photos 複製出來，檔案數要是 %d 個以上。", local, others, local)
}

// countOldErrors 執行 find-old-errors.sql（54 號），只統計每一種可能寫錯的紀錄有幾筆。
// 這些是舊規則已經存進資料庫的內容，升級不會自動更正，也不是升級造成的。
func (r *copyRun) countOldErrors() {
	if r.oldErrors == "" {
		return
	}
	f, err := os.Open(r.oldErrors)
	r.check(err == nil, "打不開 -old-errors 指定的檔案")
	defer func() { _ = f.Close() }()
	cmd := exec.CommandContext(r.ctx, "docker", "exec", "--interactive", r.pg.name,
		"psql", "-X", "-q", "--csv", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate", "-U", "assetpilot", "-d", dbOld)
	cmd.Stdin = f
	out, err := cmd.Output()
	r.check(err == nil, "無法執行 -old-errors 指定的檔案")
	rows, err := csv.NewReader(strings.NewReader(string(out))).ReadAll()
	r.check(err == nil && len(rows) > 0 && slices.Equal(rows[0][:3], []string{"檢查", "把握", "使用者"}), "-old-errors 的結果格式不對")
	type group struct {
		user        int
		check, sure string
	}
	found := map[group]int{}
	for _, row := range rows[1:] {
		found[group{r.number(row[2]), row[0], row[1]}]++
	}
	if len(found) == 0 {
		r.report.pass("舊紀錄", "沒有找到舊規則可能寫錯的紀錄")
		return
	}
	text := "舊規則可能寫錯的紀錄有 " + strconv.Itoa(len(rows)-1) + " 筆。這些已經存在資料庫，升級不會自動更正，也不是升級造成的差異："
	for _, g := range sortedKeys(found, func(a, b group) int {
		if a.user != b.user {
			return a.user - b.user
		}
		return strings.Compare(a.check, b.check)
	}) {
		text += fmt.Sprintf("\n  - 使用者 %d：%s（%s）%d 筆", g.user, g.check, g.sure, found[g])
	}
	r.report.note("%s", text)
}
