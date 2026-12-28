package backup

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"maps"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var fixedNow = time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)

func databaseURL(s *store.Store) string {
	c := s.Pool.Config().ConnConfig
	return fmt.Sprintf("postgres://%s:%s@%s:%d/%s", c.User, c.Password, c.Host, c.Port, c.Database)
}

// newService 建立只給一個測試使用的 Service。env 會蓋掉預設值。
func newService(t testing.TB, s *store.Store, env map[string]string) *Service {
	t.Helper()
	values := map[string]string{"DATABASE_URL": databaseURL(s), "ENV_PATH": filepath.Join(t.TempDir(), "data", ".env"), "NODE_ENV": "test"}
	maps.Copy(values, env)
	return serviceWith(t, s, config.FromMap(values))
}

func serviceWith(t testing.TB, s *store.Store, env config.Env) *Service {
	log := slog.New(slog.NewTextHandler(t.Output(), nil))
	var ticks atomic.Int64 // 每次呼叫往後一毫秒，紀錄才分得出先後
	now := func() time.Time { return fixedNow.Add(time.Duration(ticks.Add(1)) * time.Millisecond) }
	client := &http.Client{Transport: &bucket{}}
	d := &core.Deps{
		Env: env, Store: s, Log: log, Now: now, HTTP: client,
		Keys:  keyring.NewDB(keyring.Options{Store: s, Env: env, Now: now, HTTP: client, Log: log}),
		Audit: audit.New(audit.Options{Store: s, Env: env, Now: now, Log: log}),
	}
	d.Access = &access.Guard{Auth: signedIn{}, Ledgers: noLedger{}}
	return From(d)
}

// bucket 是放在記憶體的物件儲存，不連到外部。鍵是網址的路徑。
type bucket struct {
	mu      sync.Mutex
	objects map[string][]byte
	refuse  bool
}

func (*bucket) SimulatesNetwork() {}

func (b *bucket) RoundTrip(r *http.Request) (*http.Response, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	body, found := b.objects[r.URL.Path]
	status := http.StatusOK
	switch {
	case b.refuse:
		status = http.StatusForbidden
	case r.Method == http.MethodPut:
		content, err := io.ReadAll(r.Body)
		if err != nil {
			return nil, err
		}
		if b.objects == nil {
			b.objects = map[string][]byte{}
		}
		b.objects[r.URL.Path], body = content, nil
	case !found:
		status = http.StatusNotFound
	}
	return &http.Response{StatusCode: status, Header: http.Header{"Etag": {`"fixture"`}}, Body: io.NopCloser(bytes.NewReader(body)), ContentLength: int64(len(body))}, nil
}

func (s *Service) bucket() *bucket { return s.d.HTTP.Transport.(*bucket) }

// signedIn 用 X-Test-User 決定身分：super、admin、readonly、user，沒有就是未登入。
type signedIn struct{}

// 這些身分沒有資料列，也沒有登入時間，所以略過身分確認。確認的規則用真正的登入測試，見 confirm_test.go。
func init() {
	real := confirm
	confirm = func(d *core.Deps, r *http.Request, id auth.Identity) error {
		if r.Header.Get("X-Test-User") != "" {
			return nil
		}
		return real(d, r, id)
	}
}

func (signedIn) Authenticate(r *http.Request) (auth.Identity, error) {
	user := r.Header.Get("X-Test-User")
	if user == "" {
		return auth.Identity{}, httpapi.Reject(401, "請先登入")
	}
	return auth.Identity{OwnerID: user, ActorID: user, IsAdmin: user != "user", IsSuperAdmin: user == "super"}, nil
}

func (signedIn) CheckAdmin(r *http.Request, id auth.Identity, super bool) error {
	if !id.IsAdmin || super && !id.IsSuperAdmin || id.ActorID == "readonly" && r.Method != http.MethodGet {
		return httpapi.Reject(403, "需要管理員權限")
	}
	return nil
}

type noLedger struct{ access.Ledgers }

func (noLedger) IsDataPath(string) bool { return false }

// router 只登記這個套件的路由。
func router(s *Service) http.Handler {
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	Register(rt, s.d)
	return rt
}

// contents 讀出 public 每張表的筆數與內容摘要。
func contents(t testing.TB, s *store.Store) map[string]string { return contentsOf(t, s, "public") }

func contentsOf(t testing.TB, s *store.Store, schema string) map[string]string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), "SELECT tablename::text FROM pg_tables WHERE schemaname = $1", schema)
	if err != nil {
		t.Fatal(err)
	}
	tables, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	out := map[string]string{}
	for _, name := range tables {
		out[name] = testdb.One[string](t, s, `SELECT count(*) || ' ' || md5(coalesce(string_agg(x::text, E'\n' ORDER BY x::text COLLATE "C"), '')) FROM `+ident(schema)+"."+ident(name)+" x")
	}
	return out
}

func diff(t testing.TB, what string, got, want map[string]string) {
	t.Helper()
	for _, name := range slices.Sorted(maps.Keys(want)) {
		if got[name] != want[name] {
			t.Errorf("%s：%s 的內容不同，得到 %q，應為 %q", what, name, got[name], want[name])
		}
	}
	for name := range got {
		if _, ok := want[name]; !ok {
			t.Errorf("%s：多了資料表 %s", what, name)
		}
	}
}

// forgotten 是還原後應有的內容：手機通知的登記一律清空，其餘和 want 相同。
func forgotten(want map[string]string) map[string]string {
	out := maps.Clone(want)
	out["push_devices"] = "0 d41d8cd98f00b204e9800998ecf8427e"
	for _, name := range []string{"apple_grants", "apple_grant_flights"} {
		if _, exists := out[name]; !exists {
			out[name] = "0 d41d8cd98f00b204e9800998ecf8427e"
		}
	}
	return out
}

// tableCount 是資料表的數量。舊結構多了三張已經不用的表。
func tableCount() int {
	if testdb.Legacy() {
		return 78
	}
	return 75
}

func structure(t testing.TB, s *store.Store) string {
	t.Helper()
	objects, err := store.SchemaObjects(t.Context(), s.Pool)
	if err != nil {
		t.Fatal(err)
	}
	return store.SchemaFingerprint(objects)
}

const awkward = "引號 ' \" 分號 ; $1 $$ -- 註解 /* 區塊 */ 反斜線 \\' \\n\n換行\t🙂 é COMMIT; ') VALUES (' ' "

var allowedValues = regexp.MustCompile(`'([^']*)'::text|\((\d+)\)::bigint`)

type columnInfo struct {
	Name, Type        string
	NotNull           bool
	Check             string
	Parent, ParentKey *string
}

func columnsOf(t testing.TB, s *store.Store) map[string][]columnInfo {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `
		SELECT c.relname::text, a.attname::text, format_type(a.atttypid, a.atttypmod), a.attnotnull,
		  coalesce((SELECT string_agg(pg_get_constraintdef(k.oid), ' ') FROM pg_constraint k
		    WHERE k.conrelid = c.oid AND k.contype = 'c' AND a.attnum = ANY (k.conkey) AND cardinality(k.conkey) = 1), ''),
		  f.confrelid::regclass::text, (SELECT p.attname::text FROM pg_attribute p WHERE p.attrelid = f.confrelid AND p.attnum = f.confkey[1])
		FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
		LEFT JOIN pg_constraint f ON f.conrelid = c.oid AND f.contype = 'f' AND f.conkey = ARRAY[a.attnum]
		WHERE n.nspname = 'public' AND c.relkind = 'r' ORDER BY c.relname, a.attnum`)
	if err != nil {
		t.Fatal(err)
	}
	tables := map[string][]columnInfo{}
	for rows.Next() {
		var table string
		var c columnInfo
		if err := rows.Scan(&table, &c.Name, &c.Type, &c.NotNull, &c.Check, &c.Parent, &c.ParentKey); err != nil {
			t.Fatal(err)
		}
		tables[table] = append(tables[table], c)
	}
	if err := rows.Err(); err != nil {
		t.Fatal(err)
	}
	return tables
}

// value 產生一欄的內容。需要用參數傳入的文字放在 text。
func (c columnInfo) value(i int, bigint string) (sql string, text bool) {
	switch {
	case c.Parent != nil:
		return fmt.Sprintf("(SELECT %s FROM %s ORDER BY 1 LIMIT 1 OFFSET %d)", ident(*c.ParentKey), *c.Parent, i), false
	case strings.Contains(c.Check, "= ANY"):
		allowed := allowedValues.FindAllStringSubmatch(c.Check, -1)
		return "'" + allowed[i%len(allowed)][1] + allowed[i%len(allowed)][2] + "'", false
	case strings.Contains(c.Check, "= 1"): // 只能有一列的設定
		return "1", false
	case i == 2 && !c.NotNull:
		return "NULL", false
	case c.Type == "double precision" && c.NotNull: // 舊結構的整數欄位。值是整數，但型別放得下小數與很大的數字
		return []string{nodeBigint, "0.1", "1e+21"}[i], false
	case c.Type == "bigint" && c.NotNull && i < 2:
		return fmt.Sprintf("%s::bigint - %d", bigint, i), false
	case c.Type == "bigint", c.Type == "integer", c.Type == "double precision":
		return fmt.Sprint(i + 8), false
	case c.Name == "overseas_fee_rate":
		return "1.50", false
	case c.Type == "numeric":
		return []string{"123456789012345678901.123456789012345", "0.10", "0.000000000000000001"}[i], false
	case c.Type == "boolean":
		return fmt.Sprint(i%2 == 0), false
	}
	return "", true
}

// fill 在每張空的表放最多三列難處理的內容。欄位的限制和外部鍵都從資料庫讀，新增資料表時不必改測試。
func fill(t testing.TB, s *store.Store, bigint string) {
	t.Helper()
	tables := columnsOf(t, s)
	insert := func(table string, i int) error {
		var names, values []string
		var args []any
		for _, c := range tables[table] {
			value, text := c.value(i, bigint)
			if text {
				args = append(args, fmt.Sprintf("%s%s-%s-%d", awkward, table, c.Name, i))
				value = fmt.Sprintf("$%d", len(args))
			}
			names, values = append(names, ident(c.Name)), append(values, value)
		}
		_, err := s.Pool.Exec(t.Context(), "INSERT INTO "+ident(table)+" ("+strings.Join(names, ", ")+") VALUES ("+strings.Join(values, ", ")+")", args...)
		return err
	}
	empty := func(table string) bool { return testdb.One[int](t, s, "SELECT count(*) FROM "+ident(table)) == 0 }
	// 外部鍵指向的表要先有資料，所以失敗的留到下一輪。
	for pending := slices.Sorted(maps.Keys(tables)); len(pending) > 0; {
		var failed []string
		var reasons error
		for _, table := range pending {
			if !empty(table) {
				continue
			}
			for i := range 3 {
				if err := insert(table, i); err != nil && i == 0 {
					failed, reasons = append(failed, table), errors.Join(reasons, fmt.Errorf("%s: %w", table, err))
					break
				}
			}
		}
		if len(failed) == len(pending) {
			t.Fatal("無法準備測試資料：", reasons)
		}
		pending = failed
	}
}

// ageSchema 把資料庫改成從舊版升級上來的樣子（見 db/schema.upgraded），並放入現在的規則不收、
// 舊資料庫卻可能留著的內容：無限大、NaN，以及指向已刪除股票的紀錄。要在 fill 之後呼叫。
func ageSchema(t testing.TB, s *store.Store) {
	t.Helper()
	for line := range strings.Lines(db.Upgraded) {
		if strings.HasPrefix(line, "#") {
			continue
		}
		fields := strings.Split(strings.TrimSuffix(line, "\n"), "\t")
		table, name, _ := strings.Cut(fields[1], ".")
		alter, definition := "ALTER TABLE "+ident(table), fields[2]
		if fields[0] == "constraint" {
			testdb.Exec(t, s, alter+" DROP CONSTRAINT IF EXISTS "+name)
			if name == "stock_transactions_stock_fk" {
				testdb.Exec(t, s, "UPDATE stock_transactions SET stock_id = 'deleted' WHERE ctid = (SELECT ctid FROM stock_transactions LIMIT 1)")
			}
			if definition != "-" {
				testdb.Exec(t, s, alter+" ADD CONSTRAINT "+name+" "+definition)
			}
			continue
		}
		if testdb.Legacy() { // 舊結構的欄位已經是另一個時期的定義
			continue
		}
		alter += " ALTER COLUMN " + name
		_, value, found := strings.Cut(definition, " DEFAULT ")
		if found {
			testdb.Exec(t, s, alter+" SET DEFAULT "+value)
		} else {
			testdb.Exec(t, s, alter+" DROP DEFAULT")
		}
		if !strings.Contains(definition, "NOT NULL") {
			testdb.Exec(t, s, alter+" DROP NOT NULL")
		}
	}
	const check = "transactions_amount_nonnegative"
	definition := testdb.One[string](t, s, "SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = $1", check)
	testdb.Exec(t, s, "ALTER TABLE transactions DROP CONSTRAINT "+check)
	testdb.Exec(t, s, "UPDATE transactions SET amount = 'NaN' WHERE ctid = (SELECT ctid FROM transactions LIMIT 1)")
	testdb.Exec(t, s, "ALTER TABLE transactions ADD CONSTRAINT "+check+" "+definition)
	testdb.Exec(t, s, "UPDATE recurring SET amount = 'Infinity'")
}

// node 讓現行 Node 程式匯出或還原一份加密備份。
func node(t testing.TB, s *store.Store, action, file string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "backup-roundtrip.mjs", action, file)
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=Asia/Taipei", "DATABASE_URL=" + databaseURL(s), "BACKUP_PASSPHRASE=" + testPhrase,
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var output bytes.Buffer
	cmd.Stdout, cmd.Stderr = &output, &output
	if err := cmd.Run(); err != nil {
		t.Fatalf("Node 無法執行 %s：%v\n%s", action, err, output.String())
	}
}
