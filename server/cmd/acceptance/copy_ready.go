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
const signInSQL = `WITH bare AS (
	SELECT u.id, coalesce(u.is_admin, 0) = 1 AS admin FROM users u
	WHERE coalesce(u.is_active, 1) = 1 AND coalesce(u.google_id, '') = '' AND NOT EXISTS (SELECT 1 FROM passkey_credentials p WHERE p.user_id = u.id)
) SELECT count(*), count(*) FILTER (WHERE admin),
	count(*) FILTER (WHERE EXISTS (SELECT 1 FROM account_recovery_codes c WHERE c.user_id = bare.id AND coalesce(c.used_at, 0) = 0 AND coalesce(c.revoked_at, 0) = 0))
	FROM bare`

func (r *copyRun) checkSignIn() {
	// v6 的 App 在登入前拿不到檢查碼，所以這項檢查從來沒有真正執行過。登入安全的修正整合之後才會開始。
	if v := strings.ToLower(strings.TrimSpace(r.values["PLAY_INTEGRITY_ENFORCE"])); slices.Contains([]string{"1", "true", "yes", "on"}, v) {
		r.report.prepare("設定檔的 PLAY_INTEGRITY_ENFORCE 是開啟的。v6 其實沒有檢查到任何 Android 裝置，升級後會第一次真正執行，沒有通過的人不能用 Google 登入。\n" +
			"  - 先改成 false 再升級，觀察紀錄確認真正的手機都會通過，再打開。")
	}
	type row struct{ All, Admins, Recoverable int }
	n := collect[row](r, dbOld, signInSQL)[0]
	if n.All == 0 {
		r.report.pass("登入方式", "每個啟用中的帳號都有 Google 或 Passkey，升級後都能登入")
		return
	}
	r.report.prepare("沒有 Google 也沒有 Passkey 的啟用帳號有 %d 個，其中 %d 個是管理員。升級後只能用這兩種方式登入，這些人會進不來。\n"+
		"  - 這些帳號裡，%d 個還有沒用過的復原碼，升級後可以用復原碼進來加 Passkey；另外 %d 個沒有。\n"+
		"  - 怎麼救：趁還能登入時，請他們到「設定」的帳號安全頁新增 Passkey，或綁定 Google 帳號。暫時做不到的，至少先產生復原碼並存好。\n"+
		"  - 已經登入不了、也沒有復原碼的人，升級後無法自己救回，要在升級前先處理。",
		n.All, n.Admins, n.Recoverable, n.All-n.Recoverable)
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
