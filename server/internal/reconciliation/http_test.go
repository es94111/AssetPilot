package reconciliation

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// IMP-02：寫到第二批時資料庫斷線或拒絕某一列，不留下任何資料，鎖要放開，重送同一份檔案要成功。
func TestFailedImportLeavesNothing(t *testing.T) {
	const rows = 2500
	var content strings.Builder
	content.WriteString("日期,金額,摘要\n")
	for i := range rows {
		fmt.Fprintf(&content, "2027-01-01,%d,第%d列\n", i+1, i)
	}
	body := csvBody(content.String(), "")
	for _, c := range []struct{ name, action, message string }{
		{"資料庫斷線", "PERFORM pg_terminate_backend(pg_backend_pid());", "terminating connection due to administrator command"},
		{"中間某一列失敗", "RAISE EXCEPTION 'row refused';", "row refused"},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := testdb.New(t)
			testdb.User(t, s, "u")
			// 序列不受還原影響，只有第一次會失敗。能讀到第一列，證明前一批確實已經寫入。
			testdb.Exec(t, s, "CREATE SEQUENCE attempts")
			testdb.Exec(t, s, `CREATE FUNCTION fail_once() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
				IF NOT EXISTS (SELECT FROM reconciliation_items WHERE statement_description = '第0列') THEN RAISE EXCEPTION 'first batch missing'; END IF;
				IF nextval('attempts') = 1 THEN `+c.action+` END IF; RETURN NEW; END $$`)
			testdb.Exec(t, s, `CREATE TRIGGER fail_once AFTER INSERT ON reconciliation_items FOR EACH ROW WHEN (NEW.statement_description = '第1700列') EXECUTE FUNCTION fail_once()`)
			e := newSite(t, s)
			r := e.send("u", "POST", "import", body)
			if r.Status != 500 || text(r.Body) != text(obj{"error": "對帳匯入失敗，已整批回滾", "message": c.message, "failedAt": "writing"}) {
				t.Fatalf("失敗的回應不符：%v", r)
			}
			count := func() string {
				return testdb.One[string](t, s, "SELECT (SELECT count(*) FROM reconciliation_sessions) || '/' || (SELECT count(*) FROM reconciliation_items)")
			}
			if got := count(); got != "0/0" {
				t.Fatalf("留下寫到一半的資料：%s", got)
			}
			p, ok := imports.StateFrom(e.d).Progress("u")
			if imports.StateFrom(e.d).Busy("u") || !ok || p.CompletedAt == nil || p.Processed != 0 || p.Total != rows || p.Phase != "writing" {
				t.Fatalf("鎖沒有放開，或進度沒有結果：%+v", p)
			}
			if r := e.send("u", "POST", "import", body); r.Status != 200 || r.Body["statementTotal"] != float64(rows) {
				t.Fatalf("重送應該成功：%v", r)
			}
			if got := count(); got != fmt.Sprintf("1/%d", rows) {
				t.Fatalf("重送後的資料不符：%s", got)
			}
			if got := testdb.One[string](t, s, "SELECT string_agg(result, ',' ORDER BY result) FROM data_operation_audit_log WHERE action = 'import_reconciliation'"); got != "failed,success" {
				t.Errorf("稽核不符：%s", got)
			}
		})
	}
}

// 遇到死結會整段重跑，不能多出一筆紀錄或重複計算。
func TestDeadlockRetryStartsOver(t *testing.T) {
	s := testdb.New(t)
	seed(t, s, "u")
	testdb.Exec(t, s, "CREATE SEQUENCE attempts")
	testdb.Exec(t, s, `CREATE FUNCTION deadlock_once() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
		IF nextval('attempts') = 1 THEN RAISE EXCEPTION 'deadlock' USING ERRCODE = '40P01'; END IF; RETURN NULL; END $$`)
	testdb.Exec(t, s, `CREATE TRIGGER deadlock_once AFTER INSERT ON reconciliation_items FOR EACH STATEMENT EXECUTE FUNCTION deadlock_once()`)
	e := newSite(t, s)
	r := e.send("u", "POST", "import", csvBody(statementCSV, ""))
	id, _ := r.Body["sessionId"].(string)
	detail := e.send("u", "GET", "sessions/"+id, "")
	if r.Status != 200 || detail.Status != 200 || testdb.One[int](t, s, "SELECT count(*) FROM reconciliation_sessions") != 1 {
		t.Fatalf("重跑後的結果不符：%v %v", r, detail)
	}
	if text(detail.Body["session"].(obj)["counts"]) != text(r.Body["counts"]) {
		t.Errorf("保存的筆數和回應不同：%v %v", detail.Body["session"], r.Body["counts"])
	}
}

func TestAccess(t *testing.T) {
	s := testdb.New(t)
	for _, user := range []string{"owner", "viewer", "editor", "outsider"} {
		seed(t, s, user)
	}
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES ('l', '共用', 'owner', 'data', 1, 1, 1)`)
	testdb.Exec(t, s, `INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('l', 'owner', 'owner', 1), ('l', 'viewer', 'viewer', 1), ('l', 'editor', 'editor', 1)`)
	e := newSite(t, s)
	shared := func(user, method, path, body string) response {
		r := e.request(user, method, path, body)
		r.Header.Set("X-Ledger-Id", "l")
		w := httptest.NewRecorder()
		e.ServeHTTP(w, r)
		return decode(t, w)
	}
	body := csvBody(statementCSV, "")
	profile := `{"name":"銀行","profile":` + mapping + `}`
	mine := e.send("owner", "POST", "import", body).Body["sessionId"].(string)
	saved := e.send("owner", "POST", "profiles", profile).Body["profile"].(obj)["id"].(string)
	ours := shared("editor", "POST", "import", body)
	if ours.Status != 200 || ours.Body["ledgerTotal"] != 0.0 {
		t.Fatalf("編輯者應該能對帳，而且只讀共用帳本：%v", ours)
	}
	session := ours.Body["sessionId"].(string)
	for _, c := range []struct {
		name string
		got  response
		want int
	}{
		{"沒有登入", e.send("", "GET", "sessions", ""), 401},
		{"沒有登入匯入", e.send("", "POST", "import", body), 401},
		{"檢視者不能匯入", shared("viewer", "POST", "import", body), 403},
		{"檢視者不能新增設定", shared("viewer", "POST", "profiles", profile), 403},
		{"檢視者不能刪除設定", shared("viewer", "DELETE", "profiles?id="+saved, ""), 403},
		{"檢視者可以看", shared("viewer", "GET", "sessions/"+session, ""), 200},
		{"非成員", shared("outsider", "GET", "sessions/"+session, ""), 404},
		{"本人", e.send("owner", "GET", "sessions/"+mine, ""), 200},
		{"別人", e.send("outsider", "GET", "sessions/"+mine, ""), 404},
		{"個人帳本看不到共用的", e.send("owner", "GET", "sessions/"+session, ""), 404},
		{"共用帳本看不到個人的", shared("owner", "GET", "sessions/"+mine, ""), 404},
		{"別人的設定不能用", e.send("outsider", "POST", "import", `{"content":"a","profileId":"`+saved+`"}`), 404},
		{"別人的設定不能刪", e.send("outsider", "DELETE", "profiles?id="+saved, ""), 404},
		{"別人的帳戶不能用", e.send("outsider", "POST", "import", csvBody(statementCSV, `,"accountId":"ownerbank"`)), 404},
	} {
		if c.got.Status != c.want {
			t.Errorf("%s：得到 %d %v，應為 %d", c.name, c.got.Status, c.got.Body, c.want)
		}
	}
	if list := shared("viewer", "GET", "sessions", "").Body["sessions"].([]any); len(list) != 1 {
		t.Errorf("共用帳本應該只有一筆紀錄：%v", list)
	}
	// 資料屬於帳本，操作稽核也記在資料擁有者名下。
	if n := testdb.One[int](t, s, "SELECT count(*) FROM reconciliation_items WHERE user_id = 'data'"); n != 8 {
		t.Errorf("共用帳本存了 %d 筆明細", n)
	}
	if got := testdb.One[string](t, s, "SELECT string_agg(actor_user_id || ' ' || result, ',' ORDER BY actor_user_id) FROM ledger_audit_log WHERE ledger_id = 'l'"); got != "editor success,viewer denied_read_only,viewer denied_read_only,viewer denied_read_only" {
		t.Errorf("帳本稽核不符：%s", got)
	}
}

func TestSessionsAndItemsOrder(t *testing.T) {
	s := testdb.New(t)
	seed(t, s, "u")
	e := newSite(t, s)
	content := statementCSV
	for i := range 12 {
		content += fmt.Sprintf("\n2026-09-%02d,-%d,只有對帳單", 11-i%2, 9000+i)
	}
	var ids []string
	for range 3 {
		ids = append(ids, e.send("u", "POST", "import", csvBody(content, `,"dateWindowDays":0`)).Body["sessionId"].(string))
	}
	slices.Reverse(ids)
	var got []string
	for _, v := range e.send("u", "GET", "sessions", "").Body["sessions"].([]any) {
		got = append(got, v.(obj)["id"].(string))
	}
	if !slices.Equal(got, ids) {
		t.Errorf("對帳紀錄應該最新在前：%v，應為 %v", got, ids)
	}
	var items []string
	rank := map[any]int{KindAmountMismatch: 0, KindStatementOnly: 1, KindLedgerOnly: 2}
	for _, v := range e.send("u", "GET", "sessions/"+ids[0], "").Body["items"].([]any) {
		item := v.(obj)
		items = append(items, fmt.Sprintf("%d %s %05.0f", rank[item["kind"]], item["date"], item["statementLine"]))
	}
	if len(items) < 15 || !slices.IsSorted(items) || items[0][0] != '0' || items[len(items)-1][0] != '2' {
		t.Errorf("明細的順序不符：%q", items)
	}
}

// 從舊版升級的資料庫預設值可能不同，拿掉所有預設值後仍要能寫入相同內容。
func TestImportIgnoresColumnDefaults(t *testing.T) {
	s := testdb.New(t)
	e := newSite(t, s)
	run := func(user string) []string {
		seed(t, s, user)
		for _, r := range [][2]string{{"profiles", `{"name":"銀行","profile":` + mapping + `}`}, {"import", csvBody(statementCSV, "")}, {"import", ofxBody(broker)}} {
			if got := e.send(user, "POST", r[0], r[1]); got.Status >= http.StatusBadRequest {
				t.Fatalf("%s：%v", r[0], got)
			}
		}
		return snapshot(t, s, user)
	}
	want := run("first-user")
	testdb.Exec(t, s, `DO $$ DECLARE c record; BEGIN
		FOR c IN SELECT table_name, column_name FROM information_schema.columns WHERE table_schema = 'public' AND column_default IS NOT NULL
			AND table_name LIKE 'reconciliation%' LOOP
			EXECUTE format('ALTER TABLE %I ALTER COLUMN %I DROP DEFAULT', c.table_name, c.column_name);
		END LOOP; END $$`)
	if got := run("other-user"); !slices.Equal(got, want) {
		t.Errorf("內容不同\n%s\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestShiftDate(t *testing.T) {
	for _, c := range []struct {
		date string
		days float64
		want string
	}{
		{"2026-03-01", -1, "2026-02-28"}, {"2028-02-28", 1, "2028-02-29"}, {"2026-01-01", -1.5, "2025-12-30"}, {"2026-01-01", 1.5, "2026-01-02"},
		{"2026-01-01", 0, "2026-01-01"}, {"9999-12-31", 1, "+010000-01"}, {"0100-01-01", -40000, "-000010-06"},
	} {
		if got, err := shiftDate(c.date, c.days); err != nil || got != c.want {
			t.Errorf("shiftDate(%s, %v) = %q %v，應為 %q", c.date, c.days, got, err, c.want)
		}
	}
	if _, err := shiftDate("2026-01-01", 1e9); err == nil {
		t.Error("超出範圍應該失敗")
	}
}
