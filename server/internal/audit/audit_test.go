package audit

import (
	"bytes"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type row struct {
	Kind string         `json:"kind"`
	In   jsontext.Value `json:"in"`
	Out  jsontext.Value `json:"out"`
}

func reference(t *testing.T, kind string) []row {
	t.Helper()
	b, err := os.ReadFile("../../testdata/golden/audit.json")
	if err != nil {
		t.Fatal(err)
	}
	var rows []row
	if err := json.Unmarshal(b, &rows); err != nil {
		t.Fatal(err)
	}
	rows = slices.DeleteFunc(rows, func(r row) bool { return r.Kind != kind })
	if len(rows) < 100 {
		t.Fatalf("%s 只有 %d 筆，不能當成通過", kind, len(rows))
	}
	return rows
}

func read[T any](t *testing.T, raw jsontext.Value) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(raw, &v, json.MatchCaseInsensitiveNames(true)); err != nil {
		t.Fatal(err)
	}
	return v
}

func TestCSVMatchesNode(t *testing.T) {
	for i, c := range reference(t, "csv") {
		in := read[struct {
			Headers []string
			Rows    [][]any
		}](t, c.In)
		if got, want := BuildCSV(in.Headers, in.Rows), read[string](t, c.Out); got != want {
			t.Fatalf("第 %d 筆得到 %q，應為 %q", i, got, want)
		}
	}
}

func TestCSVValues(t *testing.T) {
	text, n, f, missing := "=x", int64(-3), 1e21, (*string)(nil)
	got := BuildCSV([]string{"h"}, [][]any{{nil, missing, &text, &n, &f, 7, int64(8), true, math.NaN(), math.Inf(-1)}, {-1e21, -0.5, "-1000.50", "-1+1", "-2 元", "-", "-1\n", "+3", "'=1", "''-5", "'70s"}})
	if want := "\ufeffh\r\n,,'=x,-3,1e+21,7,8,true,NaN,'-Infinity\r\n-1e+21,-0.5,-1000.50,'-1+1,'-2 元,'-,\"'-1\n\",'+3,''=1,'''-5,'70s\r\n"; got != want {
		t.Errorf("得到 %q，應為 %q", got, want)
	}
}

func TestHashAndDateMatchNode(t *testing.T) {
	for i, c := range reference(t, "hash") {
		in := read[[]any](t, c.In)
		s := func(n int) string { v, _ := in[n].(string); return v }
		if got, want := TxHash(s(0), s(1), s(2), in[3].(float64), s(4), s(5)), read[string](t, c.Out); got != want {
			t.Fatalf("第 %d 筆得到 %q，應為 %q", i, got, want)
		}
	}
	for _, c := range reference(t, "date") {
		in := read[string](t, c.In)
		if got, want := IsValidISO8601Date(in), read[bool](t, c.Out); got != want {
			t.Errorf("IsValidISO8601Date(%q) = %v，應為 %v", in, got, want)
		}
	}
}

func newWriter(s *store.Store, log *bytes.Buffer) *Writer {
	return New(Options{
		Store: s, Log: slog.New(slog.NewTextHandler(log, nil)),
		Now: func() time.Time { return time.Date(2026, 12, 23, 12, 0, 0, 7e6, time.FixedZone("", 8*3600)) },
	})
}

func saved(t *testing.T, s *store.Store) [][]string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `DELETE FROM data_operation_audit_log RETURNING ARRAY[user_id, role, action,
		ip_address, user_agent, result, is_admin_operation::text, metadata, "timestamp"]`)
	if err != nil {
		t.Fatal(err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowTo[[]string])
	if err != nil {
		t.Fatal(err)
	}
	return out
}

// 第一筆把原始碼出現的每個單字都當成欄位，留下來的必須和允許清單完全相同。
func TestOperationsMatchNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	var log bytes.Buffer
	w := newWriter(s, &log)
	for i, c := range reference(t, "operation") {
		in := read[struct {
			UserID, Role, Action, IPAddress, UserAgent, Result string
			IsAdminOperation                                   bool
			Metadata                                           jsontext.Value
			Headers                                            map[string]string
			Auth                                               struct {
				UserID, ActorUserID, LedgerID         string
				IsAdmin, IsSuperAdmin, IsSharedLedger bool
			}
		}](t, c.In)
		want := read[struct {
			UserID, Role, Action, IP, Agent, Result, Metadata string
			Admin                                             int
		}](t, c.Out)
		var metadata any
		if in.Metadata != nil {
			metadata = in.Metadata
		}
		if in.Headers == nil {
			w.WriteOperation(t.Context(), Entry{
				UserID: in.UserID, Role: in.Role, Action: in.Action, IPAddress: in.IPAddress, UserAgent: in.UserAgent,
				Result: in.Result, Admin: in.IsAdminOperation, Metadata: metadata,
			})
		} else {
			r := httptest.NewRequest("POST", "/", nil)
			for name, value := range in.Headers {
				var raw []byte // 案例裡是 Node 以 Latin-1 解讀後的文字
				for _, c := range value {
					raw = append(raw, byte(c))
				}
				r.Header.Set(name, string(raw))
			}
			id := auth.Identity{
				OwnerID: in.Auth.UserID, ActorID: in.Auth.ActorUserID, IsAdmin: in.Auth.IsAdmin, IsSuperAdmin: in.Auth.IsSuperAdmin,
				Ledger: &auth.LedgerAccess{ID: in.Auth.LedgerID, Shared: in.Auth.IsSharedLedger},
			}
			w.SensitiveAction(r, id, in.Action, in.Result, metadata)
		}
		admin := "0"
		if want.Admin == 1 {
			admin = "1"
		}
		expected := []string{want.UserID, want.Role, want.Action, want.IP, want.Agent, want.Result, admin, want.Metadata, "2026-12-23T04:00:00.007Z"}
		if got := saved(t, s); len(got) != 1 || !slices.Equal(got[0], expected) {
			t.Fatalf("第 %d 筆得到 %q，應為 %q", i, got, expected)
		}
	}
	if log.Len() > 0 {
		t.Errorf("不應有失敗紀錄：%s", &log)
	}
	if n := len(allowedMetadata); n != 92 { // 比 Node 多 ledger_name 和 unlinked_apple
		t.Errorf("允許的欄位有 %d 個", n)
	}
}

func TestMetadataOrder(t *testing.T) {
	got, err := filterMetadata(struct {
		Rows   int    `json:"rows"`
		Token  string `json:"token"`
		Format string `json:"format"`
		Bytes  int    `json:"byteSize"`
	}{3, "secret", "<csv>", 9})
	if want := `{"rows":3,"format":"<csv>","byteSize":9}`; err != nil || got != want {
		t.Errorf("得到 %s (%v)，應為 %s", got, err, want)
	}
	if got, err := filterMetadata(map[string]any{"token": 1}); err != nil || got != "{}" {
		t.Errorf("得到 %s (%v)", got, err)
	}
}

func TestAppleUnlinkMetadata(t *testing.T) {
	for _, unlinked := range []bool{false, true} {
		got, err := filterMetadata(map[string]any{
			"unlinked_apple":     unlinked,
			"token":              "hidden",
			"authorization_code": "hidden",
			"refresh_token":      "hidden",
		})
		want := fmt.Sprintf(`{"unlinked_apple":%t}`, unlinked)
		if err != nil || got != want {
			t.Errorf("得到 %s (%v)，應為 %s", got, err, want)
		}
	}
}

// 稽核寫不進去只留紀錄。使用者離開後仍要寫入。
func TestFailuresAreOnlyLogged(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	var log bytes.Buffer
	w := newWriter(s, &log)
	ctx, leave := context.WithCancel(t.Context())
	leave()
	r := httptest.NewRequestWithContext(ctx, http.MethodPost, "/", nil)
	r.Header.Set("User-Agent", "bad\xff")
	r.Header.Set("X-Forwarded-For", "\xfe")
	w.SensitiveAction(r, auth.Identity{ActorID: "u"}, "x", "", nil)
	if got := saved(t, s); len(got) != 1 || got[0][3] != "þ" || got[0][4] != "badÿ" {
		t.Fatalf("得到 %q，紀錄 %s", got, &log)
	}
	w.WriteOperation(t.Context(), Entry{Action: "無法轉成 JSON", Metadata: map[string]any{"rows": math.NaN()}})
	testdb.Exec(t, s, "DROP TABLE data_operation_audit_log")
	w.WriteOperation(t.Context(), Entry{UserID: "u9", Action: "寫不進去"})
	for _, want := range []string{"audit_write_failed", "無法轉成 JSON", "寫不進去", "userId=u9"} {
		if !strings.Contains(log.String(), want) {
			t.Errorf("紀錄缺少 %q：%s", want, &log)
		}
	}
}
