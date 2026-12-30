package routes_test

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"regexp"
	"slices"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// isoSite 是一套獨立的資料庫與伺服器，甲、乙與乙的共用帳本都有資料。
type isoSite struct {
	*testapp.App
	t      testing.TB
	s      *store.Store
	serial atomic.Int64
	tokens map[string]string
	photos string // 本機照片的資料夾
}

type isoOffline struct{}

// RoundTrip 對歷史股價回答「沒有資料」，其他一律連不上。連不上會重試好幾次，每個請求要等好幾秒。
func (isoOffline) RoundTrip(r *http.Request) (*http.Response, error) {
	empty := map[string]string{"www.twse.com.tw": `{"stat":"很抱歉，沒有符合條件的資料!"}`, "www.tpex.org.tw": `{"stat":"ok","tables":[]}`}[r.URL.Hostname()]
	if empty == "" {
		return nil, errors.New("測試不連外網")
	}
	return &http.Response{StatusCode: 200, Header: http.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(strings.NewReader(empty)), Request: r}, nil
}

func isoNew(t testing.TB) *isoSite {
	t.Helper()
	return isoNewWithEnv(t, nil)
}

func isoNewWithEnv(t testing.TB, extra map[string]string) *isoSite {
	t.Helper()
	s, root := testdb.New(t), t.TempDir()
	for owner, user := range map[string]string{"jia": "jia", "yi": "yi", "yishared": "yi"} {
		isoFill(t, s, owner, user)
		isoPhoto(t, root, owner)
		testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('categories-unused-' || $1, $1, 'categories-unusedname-' || $1, 'expense', '')`, owner)
		testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market) VALUES ('stocks-unused-' || $1, $1, 'stocks-unusedsymbol-' || $1, 'stocks-unusedname-' || $1, 'TW')`, owner)
	}
	testdb.User(t, s, "memberyi")
	testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('ledger-yishared', 'memberyi', 'editor', 1)")
	env := map[string]string{"APP_URL": "https://app.example.test", "TRANSACTION_PHOTO_LOCAL_DIR": root, "API_TOKEN_ENCRYPTION_KEY": strings.Repeat("a1", 32)}
	for key, value := range extra {
		env[key] = value
	}
	a := testapp.New(t, s, testapp.Options{Env: env, HTTP: isoOffline{}})
	return &isoSite{App: a, t: t, s: s, tokens: map[string]string{}, photos: root}
}

const isoPNG = "\x89PNG\r\n\x1a\niso"

// send 每次換一個來源 IP，/api/v1 每 50 次換一組權杖，結果才不會被限流蓋過。
func (v *isoSite) send(user, op, target, body string, headers ...string) *httptest.ResponseRecorder {
	v.t.Helper()
	n := v.serial.Add(1)
	method, _, _ := strings.Cut(op, " ")
	headers = append(headers, "X-Forwarded-For", fmt.Sprintf("10.%d.%d.%d", n>>16&255, n>>8&255, n&255))
	var content any
	if body != "" {
		content = []byte(body)
	}
	if webEquivalent(op) == "POST /api/transactions/{txId}/attachments" {
		content = []byte("--b\r\nContent-Disposition: form-data; name=\"photos\"; filename=\"a.png\"\r\nContent-Type: image/png\r\n\r\n" + isoPNG + "\r\n--b--\r\n")
		headers = append(headers, "Content-Type", "multipart/form-data; boundary=b")
	}
	if strings.Contains(op, " /api/v1/") {
		key := fmt.Sprintf("%s-%d", user, n/50)
		if v.tokens[key] == "" {
			v.tokens[key] = isoToken(v.t, v.s, user, int(n/50))
		}
		headers, user = append(headers, "Authorization", "Bearer "+v.tokens[key]), ""
	}
	return v.Do(user, method, target, content, headers...)
}

var (
	isoSlot  = regexp.MustCompile(`<([a-z_]+(?:-[a-z]+)?)>`)
	isoParam = regexp.MustCompile(`\{[^}]*\}`)
)

func isoID(slot, owner string) string {
	switch slot {
	case "ledger":
		return isoLedger(owner)
	case "user":
		return strings.TrimSuffix(owner, "shared")
	}
	return slot + "-" + owner
}

// fill 把每個位置換成 owner(第幾個位置) 的識別碼。
func (c isoCase) fill(op string, owner func(i int) string) (target, body string) {
	i := -1
	replace := func(text string) string {
		return isoSlot.ReplaceAllStringFunc(text, func(m string) string { i++; return isoID(m[1:len(m)-1], owner(i)) })
	}
	_, target, _ = strings.Cut(op, " ")
	for _, id := range c.path {
		loc := isoParam.FindStringIndex(target)
		target = target[:loc[0]] + replace(id) + target[loc[1]:]
	}
	if c.query != "" {
		target += "?" + replace(c.query)
	}
	return target, replace(c.body)
}

func (c isoCase) slots() int {
	return len(isoSlot.FindAllString(strings.Join(c.path, "")+c.query+c.body, -1))
}

func isoWith(target, query string) string {
	if strings.Contains(target, "?") {
		return target + "&" + query
	}
	return target + "?" + query
}

func isoOperations(t testing.TB) []string {
	t.Helper()
	a := testapp.New(t, testdb.New(t), testapp.Options{})
	return a.Router.Owned()
}

func isoFind(op string) (c isoCase, owner string, ok bool) {
	op = webEquivalent(op)
	if c, ok = isoCases[op]; ok {
		return c, "yi", true
	}
	c, ok = isoLedgerCases[op]
	return c, "yishared", ok
}

// 對照組：乙用自己的登入送出同樣的請求必須成功，而且回應或資料庫真的有變化。
// 沒有這一組，攻擊組全部得到 400 也會顯示通過。
func TestIsolationControl(t *testing.T) {
	t.Parallel()
	// 這些操作在測試環境不可能成功，但拒絕的原因證明已經通過擁有權檢查。
	expected := map[string]int{
		"POST /api/ledgers/{ledgerId}/leave": 409, "DELETE /api/ledgers/{ledgerId}": 409, "POST /api/ledgers/{ledgerId}/members": 503, "GET /api/stocks/{id}/history": 503,
	}
	for _, op := range isoOperations(t) {
		c, owner, ok := isoFind(op)
		if !ok {
			if strings.Contains(op, "{") && isoNoOwner[webEquivalent(op)] == "" {
				t.Errorf("%s 帶有識別碼，卻沒有隔離測試", op)
			}
			continue
		}
		t.Run(op, func(t *testing.T) {
			t.Parallel()
			v := isoNew(t)
			target, body := c.fill(op, func(int) string { return owner })
			before := isoVictim(t, v.s)
			w := v.send("yi", op, target, body)
			if w.Code >= 400 && w.Code != expected[webEquivalent(op)] {
				t.Errorf("對照組沒有成功：%s %s 得到 %d %s", target, body, w.Code, w.Body)
			}
			// 寫入的操作要讓快照改變，證明改到乙的資料時抓得到。batch-fetch 只查價，不寫入。
			if !strings.HasPrefix(op, "GET ") && expected[webEquivalent(op)] == 0 && webEquivalent(op) != "POST /api/stocks/batch-fetch" {
				after := slices.DeleteFunc(isoVictim(t, v.s), func(line string) bool {
					return strings.HasPrefix(line, "login_sessions ") || strings.Contains(line, "iso-token-")
				})
				if gone, added := isoDiff(before, after); len(gone)+len(added) == 0 {
					t.Error("對照組寫入成功，快照卻沒有改變")
				}
			}
			// 讀取的操作還要看得到乙的內容，證明外洩的判斷方式抓得到。
			// 帳戶走勢只有日期與金額，看別人的帳戶要得到 404，由 accounts 的 TestHistory 與 TestHistoryShared 核對。
			if quiet := map[string]bool{"GET /api/stocks/{id}/history": true, "GET /api/accounts/{id}/history": true, "GET /api/transactions/{txId}/restore-ai-note": true}; strings.HasPrefix(op, "GET ") && !quiet[webEquivalent(op)] &&
				len(isoLeaks(w.Body.String(), "")) == 0 {
				t.Errorf("對照組的回應沒有可辨識的內容，外洩時會測不出來：%s", w.Body)
			}
		})
	}
}

// isoWatch 核對一次請求：回應沒有乙的內容。資料是否改變在每個操作結束時一起核對。
func (v *isoSite) watch(op, target, body string, headers ...string) {
	v.t.Helper()
	w := v.send("jia", op, target, body, headers...)
	if w.Code == http.StatusTooManyRequests {
		v.t.Errorf("%s 被限流，這次沒有測到", op)
	}
	if leaks := isoLeaks(w.Body.String()+fmt.Sprint(w.Header()), target+body+strings.Join(headers, " ")); len(leaks) > 0 {
		v.t.Errorf("外洩：%s %s %s\n標頭 %q，狀態 %d\n看到乙的 %q", op, target, body, headers, w.Code, leaks)
	}
}

// ids 是乙的每一個識別碼，包括雜湊與端點。
func (v *isoSite) ids() []string {
	var out []string
	pattern := regexp.MustCompile(`"(?:id|[a-z_]+_id|[a-z_]+_hash|endpoint|signature|currency)": "([^"]+)"`)
	for _, line := range isoVictim(v.t, v.s) {
		for _, m := range pattern.FindAllStringSubmatch(line, -1) {
			if !slices.Contains(out, m[1]) && strings.Contains(m[1], "yi") {
				out = append(out, m[1])
			}
		}
	}
	return out
}

// LED-06：甲用自己的登入，對乙的識別碼送出每一個操作。
func TestIsolation(t *testing.T) {
	t.Parallel()
	const shards = 10
	ops := isoOperations(t)
	var sent atomic.Int64
	t.Run("操作", func(t *testing.T) {
		for shard := range shards {
			t.Run(fmt.Sprint(shard), func(t *testing.T) {
				t.Parallel()
				v := isoNew(t)
				all := v.ids()
				if len(all) < 50 {
					t.Fatalf("只找到乙的 %d 個識別碼", len(all))
				}
				before := isoVictim(t, v.s)
				for i := shard; i < len(ops); i += shards {
					v.attack(ops[i], all)
					after := isoVictim(t, v.s)
					if gone, added := isoDiff(before, after); len(gone)+len(added) > 0 {
						t.Errorf("%s 改到乙的資料\n原本 %q\n變成 %q", ops[i], gone, added)
					}
					before = after
				}
				sent.Add(v.serial.Load())
				v.crossReferences("全部操作")
				// 甲自己的資料也要還在，否則「一個識別碼換成乙的」會因為甲那一邊不存在而提早被拒絕。
				for table, id := range map[string]string{"transactions": "transactions-id-jia", "accounts": "accounts-id-jia", "categories": "categories-id-jia",
					"stocks": "stocks-id-jia", "transaction_tags": "transaction_tags-id-jia", "expense_invoices": "expense_invoices-id-jia"} {
					if testdb.One[int](t, v.s, "SELECT count(*) FROM "+table+" WHERE id = $1", id) != 1 {
						t.Errorf("甲的 %s 在測試途中不見了", id)
					}
				}
			})
		}
	})
	t.Logf("共 %d 個操作，送出 %d 個請求", len(ops), sent.Load())
}

func (v *isoSite) attack(op string, all []string) {
	v.t.Helper()
	c, _, known := isoFind(op)
	_, pattern, _ := strings.Cut(op, " ")
	ledgers := []string{"personal:yi", "ledger-yishared"}

	// 一、網址裡的每個 {…} 都換成乙的每一個識別碼，不限種類。
	if n := strings.Count(pattern, "{"); n > 0 {
		_, own := c.fill(op, func(int) string { return "jia" })
		for _, id := range all {
			target := isoParam.ReplaceAllString(pattern, id)
			v.watch(op, target, own)
			if n > 1 { // 兩層的只有附件：交易是甲的、附件是乙的，以及相反
				v.watch(op, strings.Replace(isoParam.ReplaceAllString(pattern, "\x00"), "\x00/attachments/\x00", "transactions-id-jia/attachments/"+id, 1), "")
			}
		}
	}
	for _, owner := range []string{"yi", "yishared"} {
		// 二、合法的內容，每次把一個識別碼換成乙的，其餘仍是甲的；最後全部換成乙的。
		if known {
			for k := range c.slots() {
				target, body := c.fill(op, func(i int) string {
					if i == k {
						return owner
					}
					return "jia"
				})
				v.watch(op, target, body)
			}
		}
		target, body := c.fill(op, func(int) string { return owner })
		if !known {
			target = isoParam.ReplaceAllString(pattern, isoID("users-id", owner))
		}
		v.watch(op, target, body)
		// 三、指定乙的帳本：網址、標頭、兩者都有、本文。
		for _, id := range ledgers {
			v.watch(op, isoWith(target, "ledgerId="+id), body)
			v.watch(op, target, body, "X-Ledger-Id", id)
			v.watch(op, isoWith(target, "ledgerId="+id), body, "X-Ledger-Id", id)
			v.watch(op, isoWith(target, "ledgerId=personal:jia"), body, "X-Ledger-Id", id)
			v.watch(op, isoWith(target, "ledgerId="+strings.ReplaceAll(id, "i", "%69")), body)
			if strings.HasPrefix(body, "{") {
				extra := `{"ledgerId":"` + id + `"`
				if body != "{}" {
					extra += ","
				}
				v.watch(op, target, extra+body[1:])
			}
		}
		// 四、所有常見的識別碼參數一次送出，抓出沒有列在上面的欄位。
		sink := isoSink(owner)
		var query []string
		for name, value := range sink {
			query = append(query, name+"="+value)
			v.watch(op, isoWith(target, name+"="+value), body)
		}
		v.watch(op, isoWith(target, strings.Join(query, "&")), body, "X-Push-Endpoint", "web_push_subscriptions-endpoint-"+owner)
		if !strings.HasPrefix(op, "GET ") && !strings.HasPrefix(op, "OPTIONS ") {
			var fields bytes.Buffer
			for name, value := range sink {
				fmt.Fprintf(&fields, ",%q:%q,%q:[%q]", name, value, name+"s", value)
			}
			v.watch(op, target, `{"ids":["transactions-id-`+owner+`","stocks-id-`+owner+`"]`+fields.String()+`}`)
		}
	}
	if !strings.HasPrefix(op, "GET ") { // 甲自己的登入可能剛被登出或刪除
		v.revive()
	}
}

// revive 讓甲保持可以登入，後面的操作才不會因為 401 而沒有測到。
func (v *isoSite) revive() {
	v.t.Helper()
	if testdb.One[int](v.t, v.s, "SELECT count(*) FROM users WHERE id = 'jia'") == 0 {
		v.t.Fatal("甲的帳號被刪除，後面的操作沒有測到")
	}
	testdb.Exec(v.t, v.s, "UPDATE login_sessions SET revoked_at = 0 WHERE user_id = 'jia'")
}

func isoSink(owner string) map[string]string {
	out := map[string]string{"userId": strings.TrimSuffix(owner, "shared"), "user_id": owner, "ownerId": owner, "ledger_id": isoLedger(owner), "id": "accounts-id-" + owner}
	for name, slot := range map[string]string{
		"accountId": "accounts-id", "fromAccountId": "accounts-id", "toAccountId": "accounts-id", "linkedBankId": "accounts-id", "categoryId": "categories-id",
		"parentId": "categories-parent", "tagId": "transaction_tags-id", "stockId": "stocks-id", "transactionId": "transactions-id", "attachmentId": "transaction_attachments-id",
		"invoiceId": "expense_invoices-id", "profileId": "reconciliation_import_profiles-id", "sessionId": "reconciliation_sessions-id", "subscriptionId": "webhook_subscriptions-id",
		"invitationId": "ledger_invitations-id", "recurringId": "recurring-id", "clientId": "mcp-client", "scheduleId": "report_schedules-id",
	} {
		out[name] = slot + "-" + owner
	}
	return out
}

// crossReferences 找出甲的資料指向乙的識別碼的情形。
// 有些清單查名稱時沒有核對擁有者，指得到就看得到，所以接著用甲的登入讀一遍。
func (v *isoSite) crossReferences(where string) {
	v.t.Helper()
	for _, columns := range isoColumns(v.t, v.s) {
		table := columns[0].Table
		if table == "data_operation_audit_log" || !slices.ContainsFunc(columns, func(c isoColumn) bool { return c.Name == "user_id" }) {
			continue // 稽核會照抄甲送來的識別碼
		}
		rows, err := v.s.Pool.Query(v.t.Context(), fmt.Sprintf(`SELECT to_jsonb(x)::text FROM %s x WHERE user_id = 'jia' AND to_jsonb(x)::text ~ '-yi(shared)?"'`, table))
		if err != nil {
			v.t.Fatal(err)
		}
		for rows.Next() {
			var line string
			if err := rows.Scan(&line); err != nil {
				v.t.Fatal(err)
			}
			v.t.Errorf("%s之後，甲的 %s 指向乙的資料：%s", where, table, line)
		}
		rows.Close()
	}
}

// 帳本 API 與網頁直接共用相同的領域函式及隔離測試資料，仍分開送出每一個請求。
func webEquivalent(op string) string { return strings.Replace(op, " /api/v1/ledger/", " /api/", 1) }
