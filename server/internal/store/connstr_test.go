package store

import (
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const (
	localURL   = "postgres://assetpilot:assetpilot@localhost:5432/assetpilot"
	poolerURL  = "postgresql://postgres.abcdefghijklmnopqrst:secret@aws-0-ap-northeast-1.pooler.supabase.com:6543/postgres"
	sessionURL = "postgresql://postgres.abcdefghijklmnopqrst:secret@aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres"
	directURL  = "postgresql://postgres:secret@db.abcdefghijklmnopqrst.supabase.co:5432/postgres"
)

// 對應 tests/lib/postgresConnection.test.ts 的連線字串案例，加上 node-postgres 的 TLS 判斷。
func TestConnectionStringMatchesNode(t *testing.T) {
	for _, c := range []struct {
		name, in, want string
		pooler         bool
		env            map[string]string
	}{
		{"本機不加密", localURL, localURL + "?sslmode=disable", false, nil},
		{"交易型代理", poolerURL, poolerURL + "?sslmode=verify-full", true, nil},
		{"工作階段代理", sessionURL, sessionURL + "?sslmode=verify-full", false, nil},
		{"Supabase 直連", directURL, directURL + "?sslmode=verify-full", false, nil},
		{"移除 pgbouncer", poolerURL + "?pgbouncer=true&sslmode=require", poolerURL + "?sslmode=verify-full", true, nil},
		{"重複參數取最後一個", sessionURL + "?port=5432&port=6543", sessionURL + "?port=6543&sslmode=verify-full", true, nil},
		{"主機寫在參數", localURL + "?host=aws.pooler.supabase.com", localURL + "?host=aws.pooler.supabase.com&sslmode=verify-full", false, nil},
		{"主機與埠來自環境變數", "postgres:///a", "postgres:///a?host=x.pooler.supabase.com.&sslmode=verify-full", true, map[string]string{"PGHOST": "x.pooler.supabase.com.", "PGPORT": "6543"}},
		{"沒有主機用 localhost", "postgres:///a", "postgres:///a?host=localhost&sslmode=disable", false, nil},
		{"丟掉 PostgreSQL 不認得的參數", localURL + "?schema=public&connection_limit=5&application_name=x", localURL + "?application_name=x&sslmode=disable", false, nil},
		{"ssl=true 要檢查憑證", localURL + "?ssl=true", localURL + "?sslmode=verify-full", false, nil},
		{"ssl=0", localURL + "?ssl=0", localURL + "?sslmode=disable", false, map[string]string{"PGSSLMODE": "require"}},
		{"指定憑證檔就加密", localURL + "?sslrootcert=/ca.pem", localURL + "?sslmode=verify-full&sslrootcert=%2Fca.pem", false, nil},
		{"相容模式 require 有憑證檔", localURL + "?sslmode=require&uselibpqcompat=true&sslrootcert=/ca.pem", localURL + "?sslmode=require&sslrootcert=%2Fca.pem", false, nil},
		{"相容模式 prefer 不退回明碼", localURL + "?sslmode=prefer&uselibpqcompat=true", localURL + "?sslmode=require", false, nil},
		{"相容模式不影響環境變數", localURL + "?uselibpqcompat=true", localURL + "?sslmode=verify-full", false, map[string]string{"PGSSLMODE": "require"}},
		{"no-verify 不看憑證檔", localURL + "?sslmode=no-verify&sslrootcert=/ca.pem", localURL + "?sslmode=require", false, nil},
		{"環境變數 no-verify", localURL, localURL + "?sslmode=require", false, map[string]string{"PGSSLMODE": "no-verify"}},
		{"參數裡的空格", localURL + "?options=-c+search_path%3Da%2Bb", localURL + "?options=-c%20search_path%3Da%2Bb&sslmode=disable", false, nil},
		{"Unix socket", "/var/run/postgresql assetpilot", "postgres:///assetpilot?host=%2Fvar%2Frun%2Fpostgresql&sslmode=disable", false, nil},
		{"密碼有特殊字元", "postgres://u:a^b%c%40d@h/a", "postgres://u:a%5Eb%25c%40d@h/a?sslmode=disable", false, nil},
	} {
		got, pooler, err := normalizeURL(c.in, config.FromMap(c.env))
		if err != nil || got != c.want || pooler != c.pooler {
			t.Errorf("%s\n得到 %s %v (%v)\n應為 %s %v", c.name, got, pooler, err, c.want, c.pooler)
		}
	}
}

func TestPoolSettings(t *testing.T) {
	for _, c := range []struct {
		value string
		want  int32
	}{{"25", 25}, {" 3", 3}, {"12abc", 12}, {"1e3", 1}, {"0", 0}, {"-4", 0}, {"abc", 0}, {"", 0}, {"99999999999", 2147483647}} {
		if got := positiveInt(c.value); got != c.want {
			t.Errorf("%q 得到 %d，應為 %d", c.value, got, c.want)
		}
	}
	for _, c := range []struct {
		raw  string
		max  int32
		want int32
	}{{poolerURL, 0, 10}, {poolerURL, 25, 25}, {localURL, 3, 3}, {localURL, 0, 10}} {
		s, err := open(t.Context(), c.raw, config.FromMap(nil), c.max, connectTimeout)
		if err != nil {
			t.Fatal(err)
		}
		if got := s.Pool.Config().MaxConns; got != c.want {
			t.Errorf("上限為 %d，應為 %d", got, c.want)
		}
		s.Pool.Close()
	}
}

// 對應「maintenance connections prefer DIRECT_URL and fall back to DATABASE_URL」。
func TestMaintenanceURL(t *testing.T) {
	for _, c := range []struct {
		env       map[string]string
		name, raw string
	}{
		{map[string]string{"DATABASE_URL": poolerURL, "DIRECT_URL": " " + sessionURL + " "}, "DIRECT_URL", sessionURL},
		{map[string]string{"DATABASE_URL": localURL, "DIRECT_URL": " "}, "DATABASE_URL", localURL},
		{map[string]string{"DATABASE_URL": localURL}, "DATABASE_URL", localURL},
		{nil, "DATABASE_URL", ""},
	} {
		if name, raw := maintenanceURL(config.FromMap(c.env)); name != c.name || raw != c.raw {
			t.Errorf("%v 得到 %s %s", c.env, name, raw)
		}
	}
	if !IsTransactionPooler("AWS.pooler.supabase.com.", 6543) || IsTransactionPooler("aws.pooler.supabase.com", 5432) || IsTransactionPooler("db.example.com", 6543) {
		t.Error("交易型代理判斷錯誤")
	}
}

// 對應「pg_dump uses the same destination and TLS checks as its maintenance client」。
func TestPgDumpEnv(t *testing.T) {
	dump := func(raw string, more map[string]string) string {
		t.Helper()
		values := map[string]string{"DIRECT_URL": raw, "PATH": "/bin", "PGSSLROOTCERT": "/unused.pem"}
		for k, v := range more {
			values[k] = v
		}
		env := config.FromMap(values)
		cfg, err := poolConfig(raw, env, connectTimeout)
		if err != nil {
			t.Fatal(err)
		}
		result := PgDumpEnv(cfg.ConnConfig, env)
		slices.Sort(result)
		return strings.Join(result, "\n")
	}
	want := `PATH=/bin
PGAPPNAME=assetpilot-restic
PGCONNECT_TIMEOUT=10
PGDATABASE=postgres
PGHOST=aws-0-ap-northeast-1.pooler.supabase.com
PGPASSWORD=secret
PGPORT=5432
PGSSLMODE=verify-full
PGUSER=postgres.abcdefghijklmnopqrst`
	if got := dump(sessionURL, nil); got != want {
		t.Errorf("得到\n%s\n應為\n%s", got, want)
	}
	for _, c := range []struct{ raw, want string }{
		{sessionURL + "?sslmode=require&uselibpqcompat=true", "PGSSLMODE=require"},
		{localURL + "?sslmode=disable", "PGSSLMODE=disable"},
		{sessionURL + "?sslmode=require&sslnegotiation=direct&sslnegotiation=postgres", "PGSSLNEGOTIATION=postgres"},
		{sessionURL + "?sslcrl=/revoked.pem", "PGSSLCRL=/revoked.pem"},
		{"/var/run/postgresql assetpilot", "PGHOST=/var/run/postgresql"},
		{"/var/run/postgresql assetpilot", "PGDATABASE=assetpilot"},
	} {
		if got := dump(c.raw, nil); !slices.Contains(strings.Split(got, "\n"), c.want) {
			t.Errorf("%s 沒有 %s：\n%s", c.raw, c.want, got)
		}
	}
	if got := TLSFiles(localURL + "?sslkey=/k&sslrootcert=/a&sslrootcert=/b&sslcrl=/c#x"); !slices.Equal(got, []string{"/b", "/k", "/c"}) {
		t.Errorf("憑證檔 %v", got)
	}
}
