package ledger

import (
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type referenceRow struct {
	Kind string         `json:"kind"`
	In   jsontext.Value `json:"in"`
	Out  jsontext.Value `json:"out"`
}

func reference(t *testing.T, kind string) []referenceRow {
	t.Helper()
	b, err := os.ReadFile("../../testdata/golden/ledger.json")
	if err != nil {
		t.Fatal(err)
	}
	var rows []referenceRow
	if err := json.Unmarshal(b, &rows); err != nil {
		t.Fatal(err)
	}
	rows = slices.DeleteFunc(rows, func(r referenceRow) bool { return r.Kind != kind })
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

func TestPolicyMatchesNode(t *testing.T) {
	for _, c := range reference(t, "path") {
		path, want := read[string](t, c.In), read[bool](t, c.Out)
		if got := (*Service)(nil).IsDataPath(path); got != want {
			t.Errorf("IsDataPath(%q) = %v，應為 %v", path, got, want)
		}
	}
	for _, c := range reference(t, "access") {
		in := read[struct {
			Role   auth.Role
			Method string
			Found  bool
		}](t, c.In)
		want := read[struct {
			Allowed bool
			Reason  string
		}](t, c.Out)
		err := checkAccess(in.Role, in.Method, in.Found)
		reason := ""
		if err != nil {
			reason = err.Error()
		}
		if (err == nil) != want.Allowed || reason != want.Reason {
			t.Errorf("%+v 得到 %v，應為 %+v", in, err, want)
		}
	}
	for _, c := range reference(t, "file-url") {
		in := read[struct{ URL, ID string }](t, c.In)
		if got, want := FileURL(in.URL, in.ID), read[string](t, c.Out); got != want {
			t.Errorf("FileURL(%q) = %q，應為 %q", in.ID, got, want)
		}
	}
}

// wire 還原瀏覽器實際送出的位元組。案例裡的標頭是 Node 以 Latin-1 解讀後的文字。
func wire(s string) string {
	b := []byte{}
	for _, r := range s {
		b = append(b, byte(r))
	}
	return string(b)
}

// 每一筆都用真正的資料庫執行 Resolve 與 Audit，再和 Node 的 applyLedgerContext、
// withLedgerWriteAudit 比對狀態碼、文字、身分和稽核的每個欄位。
func TestContextMatchesNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	svc := newService(t, s, nil)
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	addLedger(t, s, "shared-owner", "data-owner", "Pacific/Honolulu", "u1")
	addLedger(t, s, "shared-editor", "data-editor", "Pacific/Honolulu", "u2")
	addLedger(t, s, "shared-viewer", "data-viewer", "", "u2")
	addLedger(t, s, "shared-other", "data-other", "UTC", "u2")
	addMember(t, s, "shared-editor", "u1", "editor")
	addMember(t, s, "shared-viewer", "u1", "viewer")
	if _, err := svc.EnsurePersonal(t.Context(), "u2"); err != nil {
		t.Fatal(err)
	}
	for i, c := range reference(t, "context") {
		in := read[struct {
			Method, URL, Ledger, Address, Agent, Device string
			Status                                      int
		}](t, c.In)
		want := read[struct {
			Status int
			Body   string
			Auth   *struct {
				Owner, Actor, Timezone, Ledger string
				Role                           auth.Role
				Shared                         bool
			}
			Audits [][]string
		}](t, c.Out)
		r := httptest.NewRequest(in.Method, in.URL, nil)
		r.Header.Set("X-Forwarded-For", wire(in.Address))
		r.Header.Set("User-Agent", wire(in.Agent))
		r.Header.Set("X-AssetPilot-Device-Id", in.Device)
		if in.Ledger != "" {
			r.Header.Set("X-Ledger-Id", wire(in.Ledger))
		}
		testdb.Exec(t, s, "DELETE FROM ledger_audit_log")
		id, err := svc.Resolve(r, user("u1", "Asia/Tokyo"), false)
		if want.Auth == nil {
			var reject *httpapi.RejectError
			if !errors.As(err, &reject) || reject.Response.Status != want.Status || string(reject.Response.Body) != want.Body {
				t.Fatalf("第 %d 筆 %+v 得到 %v，應為 %d %s", i, in, err, want.Status, want.Body)
			}
		} else {
			w := want.Auth
			if err != nil || id.OwnerID != w.Owner || id.ActorID != w.Actor || id.Timezone != w.Timezone ||
				*id.Ledger != (auth.LedgerAccess{ID: w.Ledger, Role: w.Role, Shared: w.Shared}) {
				t.Fatalf("第 %d 筆 %+v 得到 %+v (%v)，應為 %+v", i, in, id, err, w)
			}
			if !readOnlyMethod(in.Method) {
				result := "failed"
				if in.Status < http.StatusBadRequest {
					result = "success"
				}
				if err := svc.Audit(t.Context(), r, id, result); err != nil {
					t.Fatal(err)
				}
			}
		}
		if got := auditRows(t, s); !slices.EqualFunc(got, want.Audits, slices.Equal) {
			t.Fatalf("第 %d 筆 %+v 的稽核是 %q，應為 %q", i, in, got, want.Audits)
		}
	}
}
