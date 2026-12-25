package main

import (
	"crypto/sha256"
	"encoding/json/v2"
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 真正的工具清單、權限查詢與 HTTP 入口都要接通。每次測試用獨立的本機資料庫。
func TestLedgerToolRoundTrip(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "planner")
	const token = "ap_api_fixture_planning"
	testdb.Exec(t, s, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
		VALUES ('plan', 'planner', 'test', $1, 'test', 'planning:read planning:write transactions:read', 1, 0, 0, 0)`, fmt.Sprintf("%x", sha256.Sum256([]byte(token))))
	site := httptest.NewServer(testapp.New(t, s, testapp.Options{}).Handler)
	t.Cleanup(site.Close)
	api, err := newAPI(site.URL, token, true)
	if err != nil {
		t.Fatal(err)
	}
	server, err := api.server(t.Context(), catalog)
	if err != nil {
		t.Fatal(err)
	}
	cs := connect(t, server)
	if out := call(t, cs, "getV1Ledgers", "{}", false); !strings.Contains(out, "personal:planner") {
		t.Fatalf("未列出個人帳本 %s", out)
	}
	const create = `{"ledgerId":"personal:planner","body":{"amount":321,"yearMonth":"2030-01","clientRef":"aabbccddeeff11223344556677889900"},"confirm":true}`
	var budget struct {
		ID string `json:"id"`
	}
	got := call(t, cs, "ledgerCreateBudget", create, false)
	if json.Unmarshal([]byte(got), &budget) != nil || budget.ID == "" {
		t.Fatalf("未取得預算 ID %s", got)
	}
	if retry := call(t, cs, "ledgerCreateBudget", create, false); !strings.Contains(retry, `"inserted":false`) {
		t.Fatalf("未辨識重送 %s", retry)
	}
	call(t, cs, "ledgerUpdateBudgetsId", fmt.Sprintf(`{"id":%q,"body":{"amount":456,"yearMonth":"2030-01","categoryId":null},"confirm":true}`, budget.ID), false)
	const query = `{"query":{"yearMonth":"2030-01"}}`
	if out := call(t, cs, "ledgerGetBudgets", query, false); !strings.Contains(out, `"amount":456`) {
		t.Fatalf("更新後查詢失敗 %s", out)
	}
	call(t, cs, "ledgerDeleteBudget", fmt.Sprintf(`{"id":%q,"confirm":true}`, budget.ID), false)
	if n := testdb.One[int](t, s, "SELECT count(*) FROM budgets WHERE user_id='planner'"); n != 0 {
		t.Fatalf("還有 %d 筆預算", n)
	}
	testdb.Exec(t, s, "UPDATE api_tokens SET revoked_at=2 WHERE id='plan'")
	call(t, cs, "ledgerGetBudgets", query, true)
}
