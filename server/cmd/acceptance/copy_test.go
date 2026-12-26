package main

import (
	"bytes"
	"encoding/json/v2"
	"os"
	"slices"
	"strings"
	"testing"

	"github.com/xuri/excelize/v2"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/parity"
)

func parse(t *testing.T, text string) any {
	t.Helper()
	var out any
	if err := json.Unmarshal([]byte(text), &out, parity.ExactNumbers); err != nil {
		t.Fatal(err)
	}
	return out
}

func TestDifferences(t *testing.T) {
	for _, tt := range []struct {
		name, before, after string
		want                []string
	}{
		{"相同", `{"a":[1,2],"b":null}`, `{"b":null,"a":[1,2]}`, nil},
		{"數字寫法", `{"amount":1.50}`, `{"amount":1.5}`, nil},
		{"金額", `{"amount":100}`, `{"amount":101}`, []string{"/amount 數字不同 100→101"}},
		{"文字金額", `{"rate":"31.40"}`, `{"rate":"31.50"}`, []string{"/rate 數字不同 31.40→31.50"}},
		{"文字金額的寫法", `{"rate":"31.40"}`, `{"rate":"31.4"}`, []string{"/rate 數字相同但寫法不同 →"}},
		{"空值與零", `{"amount":null}`, `{"amount":0}`, []string{"/amount 型別不同（空值 → 數字） →"}},
		{"文字與數字", `{"amount":"5"}`, `{"amount":5}`, []string{"/amount 型別不同（文字 → 數字） →"}},
		{"備註是數字時不顯示", `{"note":"0912345678"}`, `{"note":"0987654321"}`, []string{"/note 文字不同 →"}},
		{"少一筆只報一次", `[{"id":"a","n":1},{"id":"b","n":2},{"id":"c","n":3}]`, `[{"id":"a","n":1},{"id":"c","n":3}]`, []string{" 筆數不同 3→2", "[2] v7 少了這一筆 →"}},
		{"換了一筆", `[{"id":"a"}]`, `[{"id":"b"}]`, []string{"[1] v7 少了這一筆 →", "[1] v7 多了這一筆 →"}},
		{"順序", `[{"id":"a","date":"2026-01-01"},{"id":"b","date":"2026-01-02"}]`, `[{"id":"b","date":"2026-01-02"},{"id":"a","date":"2026-01-01"}]`, []string{" 順序不同 →"}},
		{"同一天的順序", `[{"id":"a","date":"2026-01-01"},{"id":"b","date":"2026-01-01"}]`, `[{"id":"b","date":"2026-01-01"},{"id":"a","date":"2026-01-01"}]`, []string{" 同一天的順序不同 →"}},
		{"沒有識別碼的清單", `[1,2]`, `[1]`, []string{" 筆數不同 2→1"}},
		{"多出的欄位", `{}`, `{"note":"x"}`, []string{"/note v7 多了這個欄位 →"}},
		{"使用者取的名稱", `{"我的信用卡":1}`, `{"我的信用卡":2}`, []string{"/（名稱略） 數字不同 1→2"}},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var got []string
			for _, d := range differences("", parse(t, tt.before), parse(t, tt.after)) {
				got = append(got, d.field+" "+d.what+" "+d.old+"→"+d.new)
			}
			if !slices.Equal(got, tt.want) {
				t.Errorf("得到 %q，應為 %q", got, tt.want)
			}
		})
	}
}

// 發布新版本以後，更新紀錄會多出 v6 沒有的那幾筆，其他差異仍然要抓得到。
func TestWithoutNewer(t *testing.T) {
	parse := func(version, releases string) any {
		var v any
		if err := json.Unmarshal([]byte(`{"currentVersion":"`+version+`","latestVersion":"`+version+`","localCurrentVersion":"`+version+`","releases":[`+releases+`]}`), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	const r1, r2, changed = `{"version":"1","title":"一"}`, `{"version":"2","title":"二"}`, `{"version":"1","title":"改過"}`
	old := parse("1", r1)
	for _, c := range []struct {
		name string
		now  any
		want int
	}{
		{"沒有新版本", parse("1", r1), 0},
		{"多一個新版本", parse("2", r2+","+r1), 0},
		{"舊紀錄被改掉", parse("2", r2+","+changed), 1},
		{"版本欄位和最新的一筆不同", parse("3", r2+","+r1), 3},
	} {
		if got := differences("", old, withoutNewer(old, c.now)); len(got) != c.want {
			t.Errorf("%s：得到 %d 個差異 %v，應為 %d 個", c.name, len(got), got, c.want)
		}
	}
}

func TestSafeName(t *testing.T) {
	spec, err := os.ReadFile("../../../asset_openapi.yaml")
	if err != nil {
		t.Fatal(err)
	}
	learnFields(spec)
	defer clear(knownName)
	for key, want := range map[string]bool{"amount": true, "initialBalance": true, "USD": true, "2026-12": true, "「金額」": true, "data/transactions.json": true,
		"evan": false, "someone@example.com": false, "薪轉戶": false, "Evan Wang": false} {
		if got := safeName(key) == key; got != want {
			t.Errorf("%q 可以顯示是 %v，應為 %v", key, got, want)
		}
	}
}

func TestDecodeSheets(t *testing.T) {
	a, err := decode("csv", []byte("\ufeff日期,金額,備註\n2026-01-01,100,\"午餐, 便當\"\n"))
	if err != nil {
		t.Fatal(err)
	}
	b, err := decode("csv", []byte("\ufeff日期,金額,備註\n2026-01-01,101,晚餐\n"))
	if err != nil {
		t.Fatal(err)
	}
	got := differences("", a, b)
	if len(got) != 2 || got[0].field != "[1]/「備註」" || got[0].old != "" || got[1].field != "[1]/「金額」" || got[1].new != "101" {
		t.Errorf("CSV 的差異是 %+v", got)
	}

	book := excelize.NewFile()
	for cell, value := range map[string]any{"A1": "日期", "B1": "金額", "A2": "2026-01-01", "B2": 12.5} {
		if err := book.SetCellValue("Sheet1", cell, value); err != nil {
			t.Fatal(err)
		}
	}
	var file bytes.Buffer
	if err := book.Write(&file); err != nil {
		t.Fatal(err)
	}
	x, err := decode("xlsx", file.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	if got := differences("", x, map[string]any{"工作表1": []any{map[string]any{"「日期」": "2026-01-01", "「金額」": "13"}}}); len(got) != 1 || got[0].old != "12.5" {
		t.Errorf("Excel 的差異是 %+v", got)
	}
}

func TestParseKeys(t *testing.T) {
	got := parseKeys("\ufeff# 註解\nA=1\nexport B = \"two = 2\"\r\nC='x'\nD=\nnot a line\nE=a#b\n")
	for name, want := range map[string]string{"A": "1", "B": "two = 2", "C": "x", "D": "", "E": "a#b"} {
		if v, ok := got[strings.TrimSpace(name)]; !ok || v != want {
			t.Errorf("%s 得到 %q，應為 %q", name, v, want)
		}
	}
	if len(got) != 5 {
		t.Errorf("讀到 %d 項：%v", len(got), got)
	}
}

// 只有解密、登入與網址可以進入隔離環境，會對外聯絡的設定都不行。
func TestKeptSettings(t *testing.T) {
	for name, want := range map[string]bool{
		"JWT_SECRET": true, "KEYRING_ROOT_KEK": true, "PHOTO_MASTER_KEY_OLD": true, "APP_URL": true, "VAPID_PRIVATE_KEY": true,
		"SMTP_HOST": false, "RESEND_API_KEY": false, "SENTRY_DSN": false, "DATABASE_URL": false, "DIRECT_URL": false, "OPENBAO_ADDR": false, "GOOGLE_CLIENT_SECRET": false,
		"MEGA_S4_SECRET_ACCESS_KEY": false, "ASSETPILOT_RESTIC_PASSWORD": false, "RECEIPT_OCR_API_KEY": false, "NODE_EXTRA_CA_CERTS": false, "ASSETPILOT_GO_JOBS": false, "LEGACY_URL": false,
	} {
		if kept.MatchString(name) != want {
			t.Errorf("%s 帶進隔離環境應為 %v", name, want)
		}
	}
}

// 用真正的 Node 登入權杖核對。權杖由 jsonwebtoken 9 以金鑰 "test-secret" 簽發。
func TestSignedMatchesNodeToken(t *testing.T) {
	const token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9" + "." + "eyJ1c2VySWQiOiJ1MSIsInRva2VuVmVyc2lvbiI6Mywic2Vzc2lvbklkIjoiczEiLCJpYXQiOjE4MDAwMDAwMDAsImV4cCI6MTgwMDYwNDgwMH0" + "." + "ZSUt2M10p2UqxHOdL4Fl5Y-hOQ2hxWivW1cWIkc5G_k"
	key, hash := jwtKey{secret: []byte("test-secret")}, auth.HashToken(token)
	if !key.signed("u1", 3, "s1", 1800000000123, 1800604800000, hash) {
		t.Error("正確的金鑰應該相符")
	}
	for name, other := range map[string]bool{
		"金鑰不同": jwtKey{secret: []byte("other")}.signed("u1", 3, "s1", 1800000000123, 1800604800000, hash),
		"版本不同": key.signed("u1", 4, "s1", 1800000000123, 1800604800000, hash),
		"有識別碼": jwtKey{kid: "k1", secret: []byte("test-secret")}.signed("u1", 3, "s1", 1800000000123, 1800604800000, hash),
	} {
		if other {
			t.Errorf("%s不應該相符", name)
		}
	}
}

func TestReport(t *testing.T) {
	r := newReport(false)
	r.people = 2
	q := ask("帳戶與餘額", "帳戶清單", "/api/accounts")
	r.count(q, true)
	if text := r.text(nil); !strings.Contains(text, "結果：通過") || r.failed() {
		t.Errorf("沒有差異應該通過：%s", text)
	}
	r.difference(finding{user: 1, ledger: "個人帳本", question: q, delta: delta{"/x", "數字不同", "1", "2"}, known: "刻意的差異"})
	if r.failed() {
		t.Error("只有預期的差異不應該失敗")
	}
	for i := range 7 {
		r.difference(finding{user: 2, ledger: "個人帳本", question: q, delta: delta{"/balance", "數字不同", "100", "10" + string(rune('1'+i))}})
	}
	text := r.text(nil)
	for _, want := range []string{"結果：不通過", "### 使用者 2", "帳戶與餘額：7 個", "欄位 balance：數字不同，v6 是 100，v7 是 101", "其餘 2 個省略", "預期的差異（1 個"} {
		if !strings.Contains(text, want) {
			t.Errorf("報告沒有「%s」：%s", want, text)
		}
	}
	r.hide = true
	if text := r.text(nil); strings.Contains(text, "101") || !strings.Contains(text, "金額已遮住") {
		t.Errorf("遮住金額後仍看得到：%s", text)
	}
}

// 資料庫的錯誤可能引用整列內容，副本只能留下錯誤代碼。
func TestPrivateErrors(t *testing.T) {
	l := &lab{private: true}
	got := l.visible("ERROR:  23505\nDETAIL:  Key (email)=(someone@example.com) already exists.\n")
	if got != "ERROR:  23505" {
		t.Errorf("得到 %q", got)
	}
	if got := l.visible(`ERROR:  invalid input syntax for type numeric: "祕密"`); got != "" {
		t.Errorf("得到 %q", got)
	}
}

// App 不會跟著伺服器更新，它呼叫的操作都要存在。舊版 App 用 app-calls 指令檢查。
func TestAppCallsAreServed(t *testing.T) {
	calls, err := appCalls("../../../mobile")
	if err != nil {
		t.Fatal(err)
	}
	if len(calls) < 100 {
		t.Errorf("只找到 %d 個 App 呼叫的 API，尋找的規則可能失效", len(calls))
	}
	// 分組寫在 lib/api/ 的呼叫，路徑有的先取了名字，都要找得到。
	for _, call := range []string{"PUT /api/tags/{}", "PATCH /api/user/webhooks/{}", "GET /api/user/webhooks/deliveries", "PUT /api/database/restic", "GET /api/user/mcp-credentials", "ANY /api/account/data-bundle", "GET /api/admin/data-audit", "ANY /api/admin/data-audit/export"} {
		if !slices.Contains(calls, call) {
			t.Errorf("沒有找到 App 呼叫的 %s", call)
		}
	}
	exists := served()
	for _, call := range calls {
		if !exists(call) {
			t.Errorf("App 會呼叫 %s，伺服器沒有這個操作", call)
		}
	}
	if exists("GET /api/not-real") {
		t.Error("不存在的操作應該要找不到")
	}
}
