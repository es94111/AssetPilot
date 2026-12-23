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
	s := testdb.New(t)
	if fingerprint(t, s) != db.Fingerprint {
		t.Error("db/schema.fingerprint 和 schema.sql 脫節，請執行 go run ./cmd/schema fingerprint > db/schema.fingerprint")
	}
	if err := s.VerifySchema(t.Context()); err != nil {
		t.Error(err)
	}
}

func TestVerifySchemaReportsNames(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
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
	err := s.VerifySchema(t.Context())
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
		{"多出", schema.Unexpected, []string{"限制 budgets.extra_check"}},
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
	if fingerprint(t, s) != before {
		t.Error("檢查不應修改資料庫")
	}
}

// 從舊版升級上來的資料庫要能通過檢查，但放行的只有清單上的那一種定義。
func TestVerifySchemaAcceptsUpgradedDatabase(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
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
	if err := s.VerifySchema(t.Context()); err != nil {
		t.Error(err)
	}
	testdb.Exec(t, s, "ALTER TABLE users ALTER COLUMN has_password SET DEFAULT 2")
	if err := s.VerifySchema(t.Context()); err == nil || !strings.Contains(err.Error(), "欄位 users.has_password") {
		t.Errorf("清單以外的定義仍要回報，得到 %v", err)
	}
}

// CON-14 的結構部分：兩個程式同時啟動時都只檢查，不會建立或修改任何東西。
func TestConcurrentStartupLeavesSchemaAlone(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	dsn := s.Pool.Config().ConnString()
	start := func(i int) error {
		own, err := store.Connect(t.Context(), config.FromMap(map[string]string{"DATABASE_URL": dsn}), slog.New(slog.NewTextHandler(io.Discard, nil)))
		if err != nil {
			t.Errorf("第 %d 個程式：%v", i, err)
			return nil
		}
		defer own.Pool.Close()
		return own.VerifySchema(t.Context())
	}
	testdb.Together(2, func(i int) {
		if err := start(i); err != nil {
			t.Error(err)
		}
	})
	if fingerprint(t, s) != db.Fingerprint {
		t.Error("啟動改動了結構")
	}

	testdb.Exec(t, s, "DROP SCHEMA public CASCADE")
	testdb.Exec(t, s, "CREATE SCHEMA public")
	testdb.Together(2, func(i int) {
		var schema *store.SchemaError
		if err := start(i); !errors.As(err, &schema) || !slices.Contains(schema.Missing, "資料表 users") || len(schema.Missing) != 72+4+84 {
			t.Errorf("空的資料庫應列出缺少的資料表，得到 %v", err)
		}
	})
	if got := fingerprint(t, s); got != "" {
		t.Errorf("檢查不應建立任何結構：%s", got)
	}
}
