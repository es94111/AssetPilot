package transactions_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

const now = 1_790_000_000_000

type env struct {
	*testapi.API
	t *testing.T
	s *store.Store
	d *core.Deps
}

// setup 建立使用者 u、other，和 u 的帳戶、分類與標籤。
func setup(t *testing.T) env {
	t.Helper()
	return prepare(t, testdb.New(t))
}

func prepare(t *testing.T, s *store.Store) env {
	t.Helper()
	e := env{t: t, s: s}
	testdb.User(t, s, "u")
	testdb.User(t, s, "other")
	e.API = testapi.New(t, s, transactions.Register, func(_ *httpapi.Router, d *core.Deps) { e.d = d })
	for _, a := range []struct {
		id, owner, category, kind, currency string
		fee                                 float64
		active                              int
	}{
		{"bank", "u", "bank", "銀行", "TWD", 0, 1}, {"cash", "u", "cash", "現金", "TWD", 0, 1},
		{"usd", "u", "bank", "銀行", "USD", 0, 1}, {"card", "u", "credit_card", "信用卡", "TWD", 1.5, 1},
		{"off", "u", "credit_card", "信用卡", "TWD", 1.5, 0}, {"old-off", "u", "", "信用卡", "TWD", 0, 0},
		{"theirs", "other", "bank", "銀行", "TWD", 0, 1},
	} {
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type, currency, overseas_fee_rate, is_active, initial_balance)
			VALUES ($1, $2, $1, $3, $4, $5, $6, $7, 0)`, a.id, a.owner, a.category, a.kind, a.currency, a.fee, a.active)
	}
	for _, c := range [][4]string{
		{"food", "u", "expense", ""}, {"lunch", "u", "expense", "food"}, {"dinner", "u", "expense", "food"},
		{"work", "u", "income", ""}, {"salary", "u", "income", "work"}, {"their-cat", "other", "expense", "x"},
	} {
		testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ($1, $2, $1, $3, '#112233', $4)`, c[0], c[1], c[2], c[3])
	}
	for id, active := range map[string]int{"trip": 1, "gift": 1, "stopped": 0} {
		testdb.Exec(t, s, `INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at)
			VALUES ($1, 'u', $1, $1, '#112233', $2, 1, 1)`, id, active)
	}
	return e
}

func (e env) inTx(fn func(pgx.Tx) error) error {
	e.t.Helper()
	return e.s.InTx(e.t.Context(), fn)
}

func (e env) must(err error) {
	e.t.Helper()
	if err != nil {
		e.t.Fatal(err)
	}
}

func (e env) count(where string, args ...any) int {
	e.t.Helper()
	return testdb.One[int](e.t, e.s, "SELECT count(*) FROM transactions WHERE "+where, args...)
}

// row 讀出一筆交易的所有欄位，寫法和 JSON 相同，方便整列比對。
func (e env) row(id string) map[string]any {
	e.t.Helper()
	raw := testdb.One[string](e.t, e.s, "SELECT COALESCE((SELECT to_jsonb(t)::text FROM transactions t WHERE id = $1), 'null')", id)
	var out map[string]any
	e.must(json.Unmarshal([]byte(raw), &out))
	return out
}

func (e env) wantRow(id string, want map[string]any) {
	e.t.Helper()
	got := e.row(id)
	for k, v := range want {
		if n, ok := v.(int); ok {
			v = float64(n)
		}
		if got[k] != v {
			e.t.Errorf("%s 的 %s 是 %#v，應為 %#v", id, k, got[k], v)
		}
	}
}

type created struct {
	ID        string
	TWDAmount float64 `json:"twdAmount"`
	FXFee     float64 `json:"fxFee"`
	FeeID     *string `json:"feeId"`
	UpdatedAt int64   `json:"updatedAt"`
	Inserted  bool
}

func (e env) create(body string) created {
	e.t.Helper()
	return testapi.Read[created](e.t, e.Do("u", "POST", "/api/transactions", body), 201)
}

type mutated struct {
	OK        bool    `json:"ok"`
	FXFee     float64 `json:"fxFee"`
	UpdatedAt int64   `json:"updatedAt"`
}

func (e env) put(id, body string) mutated {
	e.t.Helper()
	return testapi.Read[mutated](e.t, e.Do("u", "PUT", "/api/transactions/"+id, body), 200)
}

func ref(c string) string { return strings.Repeat(c, 32) }

// response 把拒絕的錯誤寫成「狀態碼 內容」。
func response(t *testing.T, err error) string {
	t.Helper()
	reject, ok := errors.AsType[*httpapi.RejectError](err)
	if !ok {
		t.Fatalf("不是拒絕的回應：%v", err)
	}
	return fmt.Sprint(reject.Response.Status, " ", strings.TrimSpace(string(reject.Response.Body)))
}
