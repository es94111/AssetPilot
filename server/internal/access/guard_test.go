package access_test

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// fake 同時扮演 auth 與 ledger 套件，並記下呼叫順序。
type fake struct {
	calls    []string
	role     auth.Role
	personal bool
	audit    func(ctx context.Context, result string) error
}

func (f *fake) note(s string) { f.calls = append(f.calls, s) }

func (f *fake) Authenticate(r *http.Request) (auth.Identity, error) {
	f.note("登入")
	if r.Header.Get("Cookie") == "" {
		return auth.Identity{}, httpapi.Reject(401, "未登入")
	}
	return auth.Identity{OwnerID: "me", ActorID: "me", Timezone: "Asia/Taipei"}, nil
}

func (f *fake) CheckAdmin(_ *http.Request, _ auth.Identity, super bool) error {
	f.note("管理員")
	if super {
		return httpapi.Reject(403, "一般管理員無匯出/此項權限")
	}
	return nil
}

func (f *fake) IsDataPath(path string) bool { return strings.HasPrefix(path, "/api/accounts") }

func (f *fake) PersonalJobs(*http.Request, auth.Identity) (bool, error) {
	f.note("判斷個人工作")
	return f.personal, nil
}

func (f *fake) Resolve(r *http.Request, id auth.Identity, automatic bool) (auth.Identity, error) {
	f.note("帳本")
	if f.role == auth.RoleViewer && r.Method != http.MethodGet {
		return auth.Identity{}, httpapi.Reject(403, "此帳本為唯讀，無法修改資料")
	}
	if !automatic {
		f.note("略過自動工作")
	}
	id.OwnerID, id.Ledger = "ledger-owner", &auth.LedgerAccess{ID: "l1", Role: f.role, Shared: true}
	return id, nil
}

func (f *fake) Audit(ctx context.Context, _ *http.Request, id auth.Identity, result string) error {
	f.note("稽核 " + result + " " + id.ActorID)
	if f.audit != nil {
		return f.audit(ctx, result)
	}
	return nil
}

func hook(f *fake, name string) func(context.Context, string, string) {
	return func(_ context.Context, id, _ string) { f.note(name + " " + id) }
}

func guard(f *fake) *access.Guard {
	return &access.Guard{Auth: f, Ledgers: f, Hooks: access.Hooks{
		PersonalRecurring: hook(f, "固定收支"), PersonalStockRecurring: hook(f, "定期定額"), Maintenance: hook(f, "維護"),
	}}
}

// recorder 在送出回應時留下紀錄，用來確認稽核先寫完。
type recorder struct {
	*httptest.ResponseRecorder
	f *fake
}

func (r recorder) WriteHeader(status int) { r.f.note("送出"); r.ResponseRecorder.WriteHeader(status) }

func send(f *fake, h httpapi.Handler, method, path string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, path, nil)
	r.Header.Set("Cookie", "authToken=x")
	w := recorder{httptest.NewRecorder(), f}
	httpapi.Serve(slog.New(slog.DiscardHandler), h)(w, r)
	return w.ResponseRecorder
}

func check(t *testing.T, f *fake, want ...string) {
	t.Helper()
	if !slices.Equal(f.calls, want) {
		t.Errorf("順序是 %q\n應為 %q", f.calls, want)
	}
}

func TestUser(t *testing.T) {
	f := &fake{role: auth.RoleEditor}
	h := guard(f).User(func(_ *http.Request, id auth.Identity) (*httpapi.Response, error) {
		return httpapi.JSON(200, map[string]string{"owner": id.OwnerID, "actor": id.ActorID})
	})
	if w := send(f, h, "GET", "/api/users/me"); w.Body.String() != `{"actor":"me","owner":"me"}` {
		t.Errorf("一般 API 的資料擁有者應是自己：%s", w.Body)
	}
	check(t, f, "登入", "固定收支 me", "定期定額 me", "維護 me", "送出")

	f.calls = nil
	if w := send(f, h, "GET", "/api/accounts"); w.Body.String() != `{"actor":"me","owner":"ledger-owner"}` {
		t.Errorf("帳本 API 要用帳本的資料擁有者：%s", w.Body)
	}
	check(t, f, "登入", "判斷個人工作", "維護 me", "帳本", "送出")

	f.calls, f.personal = nil, true
	h = guard(f).User(func(*http.Request, auth.Identity) (*httpapi.Response, error) { return httpapi.Empty(204), nil }, access.SkipAutomatic())
	send(f, h, "GET", "/api/accounts")
	check(t, f, "登入", "判斷個人工作", "帳本", "略過自動工作", "送出")
}

func TestUserRejectsBeforeHandler(t *testing.T) {
	f := &fake{}
	w := httptest.NewRecorder()
	h := guard(f).User(func(*http.Request, auth.Identity) (*httpapi.Response, error) {
		t.Error("未登入時不應執行處理函式")
		return httpapi.Empty(200), nil
	})
	httpapi.Serve(slog.New(slog.DiscardHandler), h)(w, httptest.NewRequest("GET", "/api/accounts", nil))
	if w.Code != 401 || w.Body.String() != `{"error":"未登入"}` {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	check(t, f, "登入")
}

func TestAdmin(t *testing.T) {
	f := &fake{}
	ok := func(*http.Request, auth.Identity) (*httpapi.Response, error) { return httpapi.Empty(200), nil }
	if w := send(f, guard(f).Admin(ok), "GET", "/api/admin/users"); w.Code != 200 {
		t.Errorf("得到 %d", w.Code)
	}
	if w := send(f, guard(f).SuperAdmin(ok), "GET", "/api/admin/users"); w.Code != 403 {
		t.Errorf("需要超級管理員，得到 %d", w.Code)
	}
}

// 稽核要在回應送出之前寫完，結果依最後的狀態碼決定。
func TestLedgerWriteAuditsBeforeResponse(t *testing.T) {
	prefix := []string{"登入", "判斷個人工作", "維護 me", "帳本"}
	for _, c := range []struct {
		name   string
		h      access.Handler
		status int
		result string
	}{
		{"成功", func(*http.Request, auth.Identity) (*httpapi.Response, error) { return httpapi.Empty(201), nil }, 201, "success"},
		{"輸入錯誤", func(*http.Request, auth.Identity) (*httpapi.Response, error) { return nil, httpapi.Reject(400, "x") }, 400, "failed"},
		{"直接回傳錯誤狀態", func(*http.Request, auth.Identity) (*httpapi.Response, error) { return httpapi.Empty(404), nil }, 404, "failed"},
		{"未預期的錯誤", func(*http.Request, auth.Identity) (*httpapi.Response, error) { return nil, errors.New("x") }, 500, "failed"},
		{"panic", func(*http.Request, auth.Identity) (*httpapi.Response, error) { panic("x") }, 500, "failed"},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := &fake{role: auth.RoleEditor}
			if w := send(f, guard(f).LedgerWrite(c.h), "POST", "/api/accounts"); w.Code != c.status {
				t.Errorf("狀態碼 %d，應為 %d", w.Code, c.status)
			}
			check(t, f, append(slices.Clone(prefix), "稽核 "+c.result+" me", "送出")...)
		})
	}
	t.Run("唯讀成員由帳本檢查記錄", func(t *testing.T) {
		f := &fake{role: auth.RoleViewer}
		send(f, guard(f).LedgerWrite(func(*http.Request, auth.Identity) (*httpapi.Response, error) {
			t.Error("不應執行處理函式")
			return httpapi.Empty(200), nil
		}), "POST", "/api/accounts")
		check(t, f, append(slices.Clone(prefix), "送出")...)
	})
	t.Run("稽核失敗時不能回報成功", func(t *testing.T) {
		f := &fake{role: auth.RoleEditor, audit: func(context.Context, string) error { return errors.New("寫不進去") }}
		w := send(f, guard(f).LedgerWrite(func(*http.Request, auth.Identity) (*httpapi.Response, error) { return httpapi.Empty(201), nil }), "POST", "/api/accounts")
		if w.Code != 500 {
			t.Errorf("得到 %d，應為 500", w.Code)
		}
	})
}

func TestAuditSurvivesClientDisconnect(t *testing.T) {
	f := &fake{role: auth.RoleEditor}
	f.audit = func(ctx context.Context, _ string) error { return ctx.Err() }
	ctx, leave := context.WithCancel(t.Context())
	r := httptest.NewRequestWithContext(ctx, "POST", "/api/accounts", nil)
	r.Header.Set("Cookie", "authToken=x")
	h := guard(f).LedgerWrite(func(*http.Request, auth.Identity) (*httpapi.Response, error) {
		leave() // 資料寫完後，使用者關掉頁面
		return httpapi.Empty(201), nil
	})
	if resp, err := h(r); err != nil || resp.Status != 201 {
		t.Fatalf("稽核不應跟著請求取消：%v", err)
	}
	if !slices.Contains(f.calls, "稽核 success me") {
		t.Errorf("沒有留下稽核：%q", f.calls)
	}
}

// 在交易裡回傳 Reject：先還原資料，再把原本的狀態碼和文字送給使用者。
func TestRejectInsideTransactionRollsBack(t *testing.T) {
	s := testdb.New(t)
	f := &fake{role: auth.RoleEditor}
	count := func() int { return testdb.One[int](t, s, "SELECT count(*) FROM users") }
	h := guard(f).LedgerWrite(func(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
		err := s.InTx(r.Context(), func(tx pgx.Tx) error {
			if err := store.LockOwner(r.Context(), tx, "accounts", id.OwnerID); err != nil {
				return err
			}
			if _, err := tx.Exec(r.Context(), `INSERT INTO users (id, email, password_hash, display_name, created_at)
				VALUES ('half', 'half@example.test', 'disabled', 'half', '')`); err != nil {
				return err
			}
			return httpapi.Reject(400, "餘額不足")
		})
		if err != nil {
			return nil, err
		}
		return httpapi.Empty(201), nil
	})
	f.audit = func(context.Context, string) error {
		if n := count(); n != 0 {
			t.Errorf("寫稽核時交易應已還原，仍有 %d 筆", n)
		}
		return nil
	}
	w := send(f, h, "POST", "/api/accounts")
	if w.Code != 400 || w.Body.String() != `{"error":"餘額不足"}` {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	if n := count(); n != 0 {
		t.Errorf("被拒絕的寫入留下 %d 筆資料", n)
	}
}
