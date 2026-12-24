package store_test

import (
	"errors"
	"io"
	"log/slog"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/db"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func fingerprint(t *testing.T, s *store.Store) string {
	t.Helper()
	objects, err := store.SchemaObjects(t.Context(), s.Pool)
	if err != nil {
		t.Fatal(err)
	}
	return store.SchemaFingerprint(objects)
}

func TestFingerprintIsCurrent(t *testing.T) {
	t.Parallel()
	s := testdb.NewFresh(t)
	if fingerprint(t, s) != db.Fingerprint {
		t.Error("db/schema.fingerprint 和 schema.sql 脫節，請執行 go run ./cmd/schema fingerprint > db/schema.fingerprint")
	}
	if extra, err := s.VerifySchema(t.Context()); err != nil || len(extra) > 0 {
		t.Error(extra, err)
	}
}

func TestVerifySchemaReportsNames(t *testing.T) {
	t.Parallel()
	s := testdb.NewFresh(t)
	for _, sql := range []string{
		"DROP TABLE web_push_vapid_config",
		"DROP INDEX idx_stocks_user",
		"ALTER TABLE accounts DROP COLUMN sort_order",
		"ALTER TABLE accounts ALTER COLUMN currency SET DEFAULT 'USD'",
		"ALTER TABLE transactions DROP CONSTRAINT transactions_type_valid",
		"ALTER TABLE budgets ADD CONSTRAINT extra_check CHECK (amount < 5)",
		"DROP TRIGGER protect_shared_ledger_owner ON users",
		"ALTER TABLE transactions DISABLE TRIGGER lock_invoice_before_transaction_delete",
		"CREATE OR REPLACE FUNCTION lock_invoice_before_transaction_delete() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN OLD; END'",
		// 以下是舊功能留下的物件，不影響目前的程式。
		"CREATE TABLE invoice_carriers (id text PRIMARY KEY)",
		"ALTER TABLE users ADD COLUMN retired_feature text",
		"CREATE INDEX extra_index ON users (retired_feature)",
	} {
		testdb.Exec(t, s, sql)
	}
	before := fingerprint(t, s)
	extra, err := s.VerifySchema(t.Context())
	var schema *store.SchemaError
	if !errors.As(err, &schema) {
		t.Fatalf("得到 %v", err)
	}
	for _, c := range []struct {
		what      string
		got, want []string
	}{
		{"缺少", schema.Missing, []string{"欄位 accounts.sort_order", "限制 transactions.transactions_type_valid", "索引 idx_stocks_user", "資料表 web_push_vapid_config", "觸發器 users.protect_shared_ledger_owner"}},
		{"不同", schema.Different, []string{"欄位 accounts.currency", "函式 lock_invoice_before_transaction_delete()", "觸發器 transactions.lock_invoice_before_transaction_delete"}},
	} {
		if !slices.Equal(c.got, c.want) {
			t.Errorf("%s得到 %q，應為 %q", c.what, c.got, c.want)
		}
		for _, name := range c.want {
			if !strings.Contains(err.Error(), name) {
				t.Errorf("錯誤訊息沒有 %s", name)
			}
		}
	}
	if want := []string{"限制 budgets.extra_check"}; !slices.Equal(extra, want) {
		t.Errorf("多出得到 %q，應為 %q", extra, want)
	}
	if fingerprint(t, s) != before {
		t.Error("檢查不應修改資料庫")
	}
}

// 部署者自己加的限制和觸發器不能讓伺服器起不來，Node 版在同樣的資料庫上可以運作。
func TestVerifySchemaAllowsExtras(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.Exec(t, s, "ALTER TABLE budgets ADD CONSTRAINT extra_check CHECK (amount < 5)")
	testdb.Exec(t, s, "CREATE FUNCTION extra() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END'")
	testdb.Exec(t, s, "CREATE TRIGGER extra_trigger BEFORE INSERT ON transactions FOR EACH ROW EXECUTE FUNCTION extra()")
	extra, err := s.VerifySchema(t.Context())
	if want := []string{"限制 budgets.extra_check", "觸發器 transactions.extra_trigger"}; err != nil || !slices.Equal(extra, want) {
		t.Errorf("得到 %q %v，應為 %q", extra, err, want)
	}
}

// 從舊版升級上來的資料庫要能通過檢查，但放行的只有清單上的那一種定義。
func TestVerifySchemaAcceptsUpgradedDatabase(t *testing.T) {
	t.Parallel()
	s := testdb.NewFresh(t)
	entries := 0
	for line := range strings.Lines(db.Upgraded) {
		if strings.HasPrefix(line, "#") {
			continue
		}
		entries++
		fields := strings.Split(strings.TrimSuffix(line, "\n"), "\t")
		table, name, _ := strings.Cut(fields[1], ".")
		if !strings.Contains(db.Fingerprint, fields[0]+"\t"+fields[1]+"\t") {
			t.Errorf("%s 已不在 schema.sql", fields[1])
			continue
		}
		alter := "ALTER TABLE " + pgx.Identifier{table}.Sanitize()
		if fields[0] == "constraint" {
			testdb.Exec(t, s, alter+" DROP CONSTRAINT "+name)
			if fields[2] != "-" {
				testdb.Exec(t, s, alter+" ADD CONSTRAINT "+name+" "+fields[2])
			}
			continue
		}
		alter += " ALTER COLUMN " + name
		if value, ok := strings.CutPrefix(fields[2][strings.IndexByte(fields[2]+" ", ' '):], " DEFAULT "); ok {
			testdb.Exec(t, s, alter+" SET DEFAULT "+value)
		} else {
			testdb.Exec(t, s, alter+" DROP DEFAULT")
		}
		if !strings.Contains(fields[2], "NOT NULL") {
			testdb.Exec(t, s, alter+" DROP NOT NULL")
		}
	}
	if entries != 42 || fingerprint(t, s) == db.Fingerprint {
		t.Fatalf("清單有 %d 項，或沒有套用", entries)
	}
	if _, err := s.VerifySchema(t.Context()); err != nil {
		t.Error(err)
	}
	testdb.Exec(t, s, "ALTER TABLE users ALTER COLUMN has_password SET DEFAULT 2")
	if _, err := s.VerifySchema(t.Context()); err == nil || !strings.Contains(err.Error(), "欄位 users.has_password") {
		t.Errorf("清單以外的定義仍要回報，得到 %v", err)
	}
}

// CON-14 的結構部分：兩個程式同時啟動時都只檢查，不會建立或修改任何東西。
func TestConcurrentStartupLeavesSchemaAlone(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	before, dsn := fingerprint(t, s), s.Pool.Config().ConnString()
	start := func(i int) error {
		own, err := store.Connect(t.Context(), config.FromMap(map[string]string{"DATABASE_URL": dsn}), slog.New(slog.NewTextHandler(io.Discard, nil)))
		if err != nil {
			t.Errorf("第 %d 個程式：%v", i, err)
			return nil
		}
		defer own.Pool.Close()
		_, err = own.VerifySchema(t.Context())
		return err
	}
	testdb.Together(2, func(i int) {
		if err := start(i); err != nil {
			t.Error(err)
		}
	})
	if fingerprint(t, s) != before {
		t.Error("啟動改動了結構")
	}

	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	testdb.Together(2, func(i int) {
		var schema *store.SchemaError
		if err := start(i); !errors.As(err, &schema) || !slices.Contains(schema.Missing, "資料表 users") || len(schema.Missing) != 72+4+83 { // 有一個索引允許缺少，見 db/schema.legacy
			t.Errorf("空的資料庫應列出缺少的資料表，得到 %v", err)
		}
	})
	if got := fingerprint(t, s); got != "" {
		t.Errorf("檢查不應建立任何結構：%s", got)
	}
}

// 部署者可以替資料庫設定任何參數，啟動檢查比的是 PostgreSQL 印出來的定義，
// 印出來的樣子會跟著參數變。結構沒有不同就不能擋下啟動。
func TestDatabaseSettingsDoNotBlockStartup(t *testing.T) {
	t.Parallel()
	for _, setting := range []string{
		"TimeZone = 'America/New_York'", "DateStyle = 'SQL, DMY'", "IntervalStyle = 'sql_standard'", "bytea_output = 'escape'", "extra_float_digits = 0",
		"standard_conforming_strings = off", "search_path = 'extra, public'", "quote_all_identifiers = on", "lc_numeric = 'C'", "array_nulls = off",
		"default_transaction_isolation = 'serializable'", "row_security = off",
	} {
		t.Run(setting, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			if setting == "standard_conforming_strings = off" && !testdb.StringRules(t, s) {
				t.Skip("PostgreSQL 19 起不能關閉 standard_conforming_strings")
			}
			name := testdb.One[string](t, s, "SELECT quote_ident(current_database())")
			testdb.Exec(t, s, "CREATE SCHEMA extra")
			testdb.Exec(t, s, "ALTER DATABASE "+name+" SET "+setting)
			s.Pool.Reset()
			if _, err := s.VerifySchema(t.Context()); err != nil {
				t.Errorf("%.300v", err)
			}
		})
	}
}

// 部署者自己加的東西不能擋下啟動。
func TestExtrasDoNotBlockStartup(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	for _, sql := range []string{
		"CREATE VIEW monthly AS SELECT date, sum(amount) FROM transactions GROUP BY date",
		"CREATE MATERIALIZED VIEW cached AS SELECT count(*) FROM users",
		"CREATE INDEX extra_index ON transactions (note)",
		"CREATE STATISTICS extra_stats ON user_id, date FROM transactions",
		"CREATE FUNCTION touch() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END'",
		"CREATE TRIGGER extra_trigger BEFORE INSERT ON accounts FOR EACH ROW EXECUTE FUNCTION touch()",
		"ALTER TABLE accounts ADD CONSTRAINT extra_check CHECK (name <> 'x')",
		"ALTER TABLE accounts ADD COLUMN extra_column text",
		"ALTER TABLE accounts ENABLE ROW LEVEL SECURITY",
		"CREATE SCHEMA other", "CREATE TABLE other.users (id int)", "CREATE TABLE extra_table (id serial PRIMARY KEY)",
		"CREATE TYPE mood AS ENUM ('a')", "COMMENT ON TABLE accounts IS '註解'", "ALTER TABLE accounts SET (fillfactor = 70)",
		"CREATE PUBLICATION extra_publication FOR TABLE accounts",
	} {
		testdb.Exec(t, s, sql)
		if _, err := s.VerifySchema(t.Context()); err != nil {
			t.Fatalf("%s：%v", sql, err)
		}
	}
}
