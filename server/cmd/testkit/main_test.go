package main

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const jwtSecret = "testkit-only-secret-0123456789"

// address 去掉連線池補上的查詢參數，testkit 不接受任何參數。
func address(s *store.Store) string {
	raw, _, _ := strings.Cut(s.Pool.Config().ConnString(), "?")
	return raw
}

func testkit[T any](t *testing.T, s *store.Store, stdin string, args ...string) T {
	t.Helper()
	var out bytes.Buffer
	env := config.FromMap(map[string]string{"TEST_DATABASE_URL": address(s), "JWT_SECRET": jwtSecret})
	if err := run(t.Context(), env, args, strings.NewReader(stdin), &out); err != nil {
		t.Fatalf("testkit %s：%v", args[0], err)
	}
	var v T
	if err := json.Unmarshal(out.Bytes(), &v, json.RejectUnknownMembers(true)); err != nil {
		t.Fatalf("%s 的輸出不是預期的 JSON：%v", args[0], err)
	}
	return v
}

type step map[string]any

// node 用 testUser.ts 執行同樣的步驟，每一步的結果各是一個元素。
func node(t *testing.T, s *store.Store, steps ...step) []any {
	t.Helper()
	input, err := json.Marshal(steps)
	if err != nil {
		t.Fatal(err)
	}
	home := t.TempDir()
	ctx, cancel := context.WithTimeout(t.Context(), time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "testkit.mjs")
	cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "HOME=" + home, "ENV_PATH=" + filepath.Join(home, ".env"),
		"JWT_SECRET=" + jwtSecret, "DATABASE_URL=" + address(s), "NODE_NO_WARNINGS=1", "TZ=" + os.Getenv("TZ")}
	cmd.Stdin = bytes.NewReader(input)
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	stdout, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.Bytes())
	}
	_, result, ok := strings.Cut(string(stdout), "RESULT ")
	var out []any
	if !ok || json.Unmarshal([]byte(result), &out) != nil {
		t.Fatal("Node 沒有回傳結果")
	}
	return out
}

var (
	identifier   = regexp.MustCompile(`[0-9a-f]{32}([0-9a-f]{32})?`)
	milliseconds = regexp.MustCompile(`^\d{13}$`)
)

// dump 讀出所有資料表，識別碼換成 <id>，時間換成和現在的差距。
func dump(t *testing.T, s *store.Store) map[string][]string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY 1`)
	if err != nil {
		t.Fatal(err)
	}
	tables, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	out := map[string][]string{}
	for _, table := range tables {
		rows, err := s.Pool.Query(t.Context(), `SELECT (SELECT jsonb_object_agg(key, value) FROM jsonb_each_text(to_jsonb(r))) FROM `+pgx.Identifier{table}.Sanitize()+` AS r`)
		if err != nil {
			t.Fatal(err)
		}
		list, err := pgx.CollectRows(rows, pgx.RowTo[map[string]*string])
		if err != nil {
			t.Fatal(err)
		}
		for _, row := range list {
			var line []string
			for _, column := range slices.Sorted(maps.Keys(row)) {
				line = append(line, column+"="+normalize(row[column]))
			}
			out[table] = append(out[table], strings.Join(line, " | "))
		}
		slices.Sort(out[table])
	}
	return out
}

func normalize(value *string) string {
	if value == nil {
		return "NULL"
	}
	v := identifier.ReplaceAllString(*value, "<id>")
	at := time.Time{}
	if milliseconds.MatchString(v) {
		ms, _ := strconv.ParseInt(v, 10, 64)
		at = time.UnixMilli(ms)
	} else if parsed, err := time.Parse("2006-01-02T15:04:05.000Z", v); err == nil {
		at = parsed
	}
	if at.IsZero() {
		return strconv.Quote(v)
	}
	// 兩邊先後執行，差幾分鐘以內視為相同。七天後到期仍看得出來。
	return "<現在" + time.Until(at).Round(24*time.Hour).String() + ">"
}

func assertSame(t *testing.T, node, kit *store.Store) {
	t.Helper()
	a, b := dump(t, node), dump(t, kit)
	for _, table := range slices.Sorted(maps.Keys(b)) {
		if len(a[table]) != len(b[table]) {
			t.Errorf("%s：testUser.ts 寫入 %d 列，testkit 寫入 %d 列", table, len(a[table]), len(b[table]))
			continue
		}
		for i := range a[table] {
			if a[table][i] != b[table][i] {
				t.Errorf("%s 不同\ntestUser.ts %s\ntestkit     %s", table, a[table][i], b[table][i])
				break
			}
		}
	}
	if len(a) != len(b) {
		t.Errorf("有資料的資料表：testUser.ts %d 張，testkit %d 張", len(a), len(b))
	}
	// 識別碼已經換掉，另外核對每個分類掛在哪個上層底下。
	const parents = `SELECT string_agg(c.type || '/' || coalesce(p.name, '') || '/' || c.name, ',' ORDER BY c.type, p.name, c.name)
		FROM categories c LEFT JOIN categories p ON p.id = c.parent_id AND p.user_id = c.user_id`
	if x, y := testdb.One[*string](t, node, parents), testdb.One[*string](t, kit, parents); (x == nil) != (y == nil) || (x != nil && *x != *y) {
		t.Error("分類的上下層關係不同")
	}
}

// 同樣的參數，testkit 與 testUser.ts 寫入的資料必須相同。testUser.ts 只能在全新的結構上執行。
func TestMatchesTestUser(t *testing.T) {
	left, right := testdb.NewFresh(t), testdb.NewFresh(t)
	node(t, right, step{"action": "init"}) // Node 啟動時會補寫系統資料，兩邊都先做一次

	result := node(t, left,
		step{"action": "user", "displayName": "測試者"},
		step{"action": "user"},
		step{"action": "stock", "user": "$0"},
		step{"action": "stock", "user": "$0", "symbol": "AAPL", "name": "Apple", "market": "US"},
		step{"action": "category", "user": "$0", "type": "expense", "name": "旅行"},
		step{"action": "category", "user": "$0", "type": "expense", "name": "機票", "parentId": "$4"},
		step{"action": "category", "user": "$0", "type": "income", "name": "獎學金"},
		step{"action": "transaction", "user": "$0"},
		step{"action": "transaction", "user": "$0", "type": "income", "amount": 12.5, "currency": "USD", "originalAmount": 0.1,
			"date": "2026-02-28", "note": "薪水", "categoryId": "$6", "excludeFromStats": true},
		step{"action": "transaction", "user": "$0", "amount": 0, "currency": "", "note": ""},
	)

	owner := testkit[testUser](t, right, "", "create-user", "-display-name", "測試者")
	other := testkit[testUser](t, right, "", "create-user")
	first := testkit[stock](t, right, "", "seed-stock", "-user", owner.ID)
	testkit[stock](t, right, "", "seed-stock", "-user", owner.ID, "-symbol", "AAPL", "-name", "Apple", "-market", "US")
	travel := testkit[category](t, right, "", "seed-category", "-user", owner.ID, "-name", "旅行")
	testkit[category](t, right, "", "seed-category", "-user", owner.ID, "-name", "機票", "-parent", travel.ID)
	income := testkit[category](t, right, "", "seed-category", "-user", owner.ID, "-name", "獎學金", "-type", "income")
	made := testkit[transactionIDs](t, right, `[{},
		{"type":"income","amount":12.5,"currency":"USD","originalAmount":0.1,"date":"2026-02-28","note":"薪水","categoryId":"`+income.ID+`","excludeFromStats":true},
		{"amount":0,"currency":"","note":""}]`, "seed-transactions", "-user", owner.ID)
	if len(made.IDs) != 3 || first.Symbol != "2330" || first.Name != "台積電" || other.DisplayName != "E2E Test User" {
		t.Errorf("回傳內容不同：%v %+v %+v", made, first, other)
	}
	assertSame(t, left, right)

	// 回傳欄位也相同。
	want, ok := result[0].(map[string]any)
	if !ok || len(want) != 4 || want["displayName"] != owner.DisplayName || !strings.HasPrefix(owner.ID, "e2e_") || owner.Email != owner.ID+"@e2e.assetpilot.test" {
		t.Errorf("使用者欄位不同：%v", slices.Sorted(maps.Keys(want)))
	}

	// Node 啟動時，沒有管理員就把最早建立的使用者升為管理員。兩位幾乎同時建立，
	// 時鐘稍微往回調就會換人，所以明確指定先後。
	testdb.Exec(t, left, "UPDATE users SET created_at = '2026-01-01T00:00:00.000Z' WHERE id = $1", want["id"])
	testdb.Exec(t, right, "UPDATE users SET created_at = '2026-01-01T00:00:00.000Z' WHERE id = $1", owner.ID)

	// 登入狀態互相通用：Node 驗證 testkit 的，Go 驗證 testUser.ts 的。
	checked, ok := node(t, right, step{"action": "verify", "token": owner.Token})[0].(map[string]any)
	if !ok || checked["userId"] != owner.ID || checked["session"] != true || checked["tokenVersion"] != 0.0 {
		t.Error("Node 不接受 testkit 建立的登入狀態")
	}
	token, _ := want["token"].(string)
	claims, err := auth.Verify(secret(jwtSecret), token, time.Now())
	if err != nil || claims.UserID != want["id"] {
		t.Fatalf("Go 不接受 testUser.ts 的登入憑證：%v", err)
	}
	if n := testdb.One[int](t, left, "SELECT count(*) FROM login_sessions WHERE id = $1 AND user_id = $2 AND token_hash = $3",
		claims.SessionID, claims.UserID, auth.HashToken(token)); n != 1 {
		t.Error("找不到憑證對應的工作階段")
	}

	// 清除後兩邊剩下的資料也相同，而且只動到指定的使用者。
	node(t, left, step{"action": "cleanup", "user": want["id"]})
	if gone := testkit[cleaned](t, right, "", "cleanup", "-user", owner.ID); gone.ID != owner.ID || len(gone.Failed) != 0 {
		t.Errorf("清除結果 %+v", gone)
	}
	assertSame(t, left, right)
	if n := testdb.One[int](t, right, "SELECT count(*) FROM users"); n != 1 {
		t.Errorf("剩下 %d 位使用者，應為 1 位", n)
	}
}

// 假資料在正式站的舊結構上也要放得進去：股票沒有 created_at，交易的帳戶不可以是 NULL。
func TestSeedsLegacyDatabase(t *testing.T) {
	s := testdb.NewLegacy(t, 5)
	user := testkit[testUser](t, s, "", "create-user")
	testkit[stock](t, s, "", "seed-stock", "-user", user.ID)
	made := testkit[transactionIDs](t, s, `[{}]`, "seed-transactions", "-user", user.ID)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions WHERE account_id = ''"); len(made.IDs) != 1 || n != 1 {
		t.Errorf("交易得到 %v，資料庫有 %d 筆", made.IDs, n)
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM stocks"); n != 1 {
		t.Errorf("股票有 %d 檔", n)
	}
}

func TestRejectsOtherDatabases(t *testing.T) {
	env := map[string]string{"DATABASE_URL": "postgres://127.0.0.1:1/a_test", "JWT_SECRET": jwtSecret}
	for _, dsn := range []string{
		"", "postgres://127.0.0.1:1/assetpilot", "postgres://127.0.0.1:1/test", "postgres://127.0.0.1:1/a_test_prod",
		"postgres://127.0.0.1:1/a_test?dbname=assetpilot", "postgres://127.0.0.1:1/a_test?host=db.example.test",
		"postgres:///a_test", "https://127.0.0.1/a_test", "postgres://127.0.0.1:1/x/a_test", "host=127.0.0.1 dbname=a_test",
	} {
		for _, args := range [][]string{{"cleanup", "-user", "x"}, {"cleanup", "-user", "x", "-database-url", dsn}} {
			env["TEST_DATABASE_URL"] = dsn
			if len(args) > 3 {
				env["TEST_DATABASE_URL"] = "postgres://127.0.0.1:1/a_test"
			}
			err := run(t.Context(), config.FromMap(env), args, strings.NewReader(""), &bytes.Buffer{})
			if err == nil || !strings.Contains(err.Error(), "_test 或 _e2e") {
				t.Errorf("%q 應在連線前就拒絕：%v", dsn, err)
			}
		}
	}
}

func TestRejectsBadInput(t *testing.T) {
	s := testdb.New(t)
	attempt := func(secret, stdin string, args ...string) error {
		return run(t.Context(), config.FromMap(map[string]string{"TEST_DATABASE_URL": address(s), "JWT_SECRET": secret}), args, strings.NewReader(stdin), &bytes.Buffer{})
	}
	for _, args := range [][]string{
		{}, {"unknown"}, {"cleanup"}, {"seed-stock"}, {"create-user", "extra"}, {"create-user", "-unknown"},
		{"seed-category", "-user", "x"}, {"seed-category", "-user", "x", "-name", "a", "-type", "transfer"}, {"seed-transactions", "-user", "x"},
	} {
		if err := attempt(jwtSecret, "[]", args...); err == nil {
			t.Errorf("%q 應該失敗", args)
		}
	}
	if err := attempt(jwtSecret, `[{"amont":1}]`, "seed-transactions", "-user", "x"); err == nil {
		t.Error("拼錯的欄位應該失敗")
	}
	for _, value := range []string{"", "please-change-this-secret"} {
		if err := attempt(value, "", "create-user"); err == nil || !strings.Contains(err.Error(), "JWT_SECRET") {
			t.Errorf("JWT_SECRET=%q：%v", value, err)
		}
	}
	testdb.Exec(t, s, "UPDATE keyring_control SET enabled = 1")
	if err := attempt(jwtSecret, "", "create-user"); err == nil || !strings.Contains(err.Error(), "金鑰環") {
		t.Errorf("金鑰環啟用時不應簽發無效的憑證：%v", err)
	}
	if n := testdb.One[int](t, s, "SELECT (SELECT count(*) FROM users) + (SELECT count(*) FROM transactions)"); n != 0 {
		t.Errorf("失敗後留下 %d 筆資料", n)
	}
}

// 重新驗證身分的瀏覽器測試會用到：再登入一次、讓登入變舊、計算 Passkey。
func TestLogins(t *testing.T) {
	s := testdb.New(t)
	user := testkit[testUser](t, s, "", "create-user")
	again := testkit[session](t, s, "", "login", "-user", user.ID)
	if again.Token == user.Token || testdb.One[int](t, s, "SELECT count(*) FROM login_sessions WHERE token_hash = $1", auth.HashToken(again.Token)) != 1 {
		t.Error("沒有建立新的登入")
	}
	newest := testdb.One[int64](t, s, "SELECT max(login_at) FROM login_sessions")
	if n := testkit[counted](t, s, "", "age-logins", "-user", user.ID); n.Count != 2 || newest-testdb.One[int64](t, s, "SELECT max(login_at) FROM login_sessions") != 600_000 {
		t.Errorf("改了 %d 筆", n.Count)
	}
	testdb.Exec(t, s, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm) VALUES ('c', $1, 'k', 'ES256')", user.ID)
	if n := testkit[counted](t, s, "", "count-passkeys", "-user", user.ID); n.Count != 1 {
		t.Errorf("有 %d 把 Passkey", n.Count)
	}
	testkit[cleaned](t, s, "", "cleanup", "-user", user.ID)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM users") + testdb.One[int](t, s, "SELECT count(*) FROM passkey_credentials"); n != 0 {
		t.Errorf("清除後還有 %d 列", n)
	}
}
