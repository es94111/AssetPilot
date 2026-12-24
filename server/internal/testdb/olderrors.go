package testdb

import (
	"fmt"
	"os"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// OldErrors 用唯讀交易執行 testdata/rules/find-old-errors.sql，回傳每一列的文字。只能在 server/internal 下一層的套件使用。
func OldErrors(t testing.TB, s *store.Store) (out []string) {
	t.Helper()
	b, err := os.ReadFile("../../testdata/rules/find-old-errors.sql")
	if err != nil {
		t.Fatal(err)
	}
	_, query, _ := strings.Cut(string(b), "BEGIN TRANSACTION READ ONLY;")
	query, _, _ = strings.Cut(query, "\nCOMMIT;")
	tx, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(t.Context()) }()
	if _, err := tx.Exec(t.Context(), "SET TRANSACTION READ ONLY"); err != nil {
		t.Fatal(err)
	}
	rows, err := tx.Query(t.Context(), strings.TrimSuffix(strings.TrimSpace(query), ";"))
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	for rows.Next() {
		v, err := rows.Values()
		if err != nil {
			t.Fatal(err)
		}
		out = append(out, strings.TrimSpace(fmt.Sprintln(v...)))
	}
	if err := rows.Err(); err != nil {
		t.Fatal(err)
	}
	return out
}
