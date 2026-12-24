package auth_test

import (
	"errors"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const appID = "abcdef1234567890abcdef1234567890"

// AUTH-14、AUTH-15。
func TestSessionExpiryAndCookie(t *testing.T) {
	db := testdb.New(t)
	app := map[string]string{"X-AssetPilot-Device-Id": appID, "User-Agent": "AssetPilotApp (iOS)"}
	for _, c := range []struct {
		name    string
		env     map[string]string
		headers map[string]string
		seconds int64
	}{
		{"瀏覽器", nil, nil, 7 * 86400},
		{"App", nil, app, 90 * 86400},
		{"瀏覽器自訂", map[string]string{"JWT_EXPIRES": "12h", "APP_JWT_EXPIRES": "1d"}, nil, 12 * 3600},
		{"App 自訂", map[string]string{"JWT_EXPIRES": "12h", "APP_JWT_EXPIRES": "1d"}, app, 86400},
		{"沒寫單位是毫秒", map[string]string{"JWT_EXPIRES": "3600"}, nil, 3},
	} {
		f := setup(t, db, c.env)
		s := f.signIn(t, "u1", 5, c.headers)
		claims, err := f.VerifyToken(t.Context(), s.Token)
		if err != nil {
			t.Fatal(c.name, err)
		}
		if claims.UserID != "u1" || claims.TokenVersion != 5 || claims.SessionID != s.ID || claims.ExpiresAt.Unix()-claims.IssuedAt.Unix() != c.seconds {
			t.Errorf("%s：%+v，效期應為 %d 秒", c.name, claims, c.seconds)
		}
		if got := testdb.One[int64](t, db, "SELECT expires_at FROM login_sessions WHERE id = $1", s.ID); got != claims.ExpiresAt.UnixMilli() {
			t.Errorf("%s：expires_at 是 %d", c.name, got)
		}
		resp := httpapi.Empty(200)
		f.SetCookie(resp, s.Token)
		cookie := resp.Cookies[0]
		if cookie.Name != "authToken" || cookie.Value != s.Token || !cookie.HttpOnly || !cookie.Secure || cookie.SameSite != http.SameSiteStrictMode ||
			cookie.Path != "/" || int64(cookie.MaxAge) != c.seconds || cookie.Domain != "" {
			t.Errorf("%s：Cookie %+v", c.name, cookie)
		}
	}
	dev := setup(t, db, map[string]string{"NODE_ENV": "development"})
	resp := httpapi.Empty(200)
	dev.SetCookie(resp, "not-a-token")
	if c := resp.Cookies[0]; c.Secure || c.MaxAge != 7*86400 {
		t.Errorf("開發環境不加 Secure，讀不到效期時用 7 天：%+v", c)
	}
	if _, err := setup(t, db, map[string]string{"JWT_EXPIRES": "很久"}).CreateSession(t.Context(), request("POST", "", nil), "u1", 0); err == nil {
		t.Error("效期設定錯誤時不應簽發")
	}
}

// AUTH-08。
func TestSessionIdleTimeout(t *testing.T) {
	f := setup(t, nil, map[string]string{"JWT_EXPIRES": "90d"})
	testdb.User(t, f.db, "u1")
	s := f.signIn(t, "u1", 0, nil)
	get := func() answer { return f.authenticate(request("GET", s.Token, nil)) }
	f.clock.Set(start.Add(14*day + time.Millisecond))
	want(t, "超過 1 毫秒", get(), 401, "登入已失效，請重新登入", true)
	f.clock.Set(start.Add(14 * day))
	want(t, "剛好 14 天", get(), 200, "", false)
	// 剛才的使用更新了 last_seen_at，期限重新起算。
	f.clock.Add(14 * day)
	want(t, "從上次使用起算", get(), 200, "", false)

	testdb.Exec(t, f.db, "UPDATE login_sessions SET last_seen_at = 0, expires_at = $1", f.clock.Now().UnixMilli())
	want(t, "登入紀錄剛好到期", get(), 401, "登入已失效，請重新登入", true)
	testdb.Exec(t, f.db, "UPDATE login_sessions SET last_seen_at = NULL, expires_at = NULL")
	want(t, "舊資料沒有時間", get(), 200, "", false)
	testdb.Exec(t, f.db, "UPDATE login_sessions SET revoked_at = NULL")
	want(t, "撤銷狀態不明", get(), 401, "登入已失效，請重新登入", true)

	ms := func(d time.Duration) *int64 { v := f.clock.Now().Add(-d).UnixMilli(); return &v }
	half := setup(t, f.db, map[string]string{"SESSION_IDLE_TIMEOUT_DAYS": "0.5"})
	half.clock.Set(f.clock.Now())
	if !half.SessionFresh(nil, ms(12*time.Hour)) || half.SessionFresh(nil, ms(12*time.Hour+time.Millisecond)) {
		t.Error("SESSION_IDLE_TIMEOUT_DAYS 接受小數")
	}
	for _, v := range []string{"0", "abc"} {
		g := setup(t, f.db, map[string]string{"SESSION_IDLE_TIMEOUT_DAYS": v})
		g.clock.Set(f.clock.Now())
		if !g.SessionFresh(nil, ms(14*day)) || g.SessionFresh(nil, ms(14*day+time.Millisecond)) {
			t.Errorf("%q 應使用 14 天", v)
		}
	}
}

// countWrites 用觸發器記下 last_seen_at 實際寫入幾次。
func countWrites(t *testing.T, f *fixture) func() int {
	t.Helper()
	testdb.Exec(t, f.db, `CREATE TABLE seen_writes (at bigint)`)
	testdb.Exec(t, f.db, `CREATE FUNCTION note_seen() RETURNS trigger LANGUAGE plpgsql AS
		$$ BEGIN INSERT INTO seen_writes VALUES (NEW.last_seen_at); RETURN NEW; END $$`)
	testdb.Exec(t, f.db, `CREATE TRIGGER note_seen BEFORE UPDATE OF last_seen_at ON login_sessions FOR EACH ROW EXECUTE FUNCTION note_seen()`)
	return func() int { return testdb.One[int](t, f.db, "SELECT count(*) FROM seen_writes") }
}

// AUTH-09。
func TestLastSeenThrottle(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	s := f.signIn(t, "u1", 0, nil)
	writes := countWrites(t, f)
	for _, c := range []struct {
		after time.Duration
		want  int
	}{{0, 0}, {5 * time.Minute, 0}, {time.Millisecond, 1}, {5 * time.Minute, 1}, {time.Millisecond, 2}} {
		f.clock.Add(c.after)
		want(t, "請求", f.authenticate(request("GET", s.Token, nil)), 200, "", false)
		if got := writes(); got != c.want {
			t.Fatalf("%v 之後寫了 %d 次，應為 %d 次", c.after, got, c.want)
		}
	}
}

func TestLastSeenConcurrent(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers+1) // 多一條給占住資料列的交易
	f := setup(t, db, nil)
	testdb.User(t, db, "u1")
	s := f.signIn(t, "u1", 0, nil)
	writes := countWrites(t, f)
	testdb.Warm(t, db, testdb.Workers)

	t.Run("對照組：先讀再寫會重複寫入", func(t *testing.T) {
		now := start.Add(6 * time.Minute).UnixMilli()
		testdb.Together(testdb.Workers, func(int) {
			seen := testdb.One[int64](t, db, "SELECT last_seen_at FROM login_sessions WHERE id = $1", s.ID)
			time.Sleep(20 * time.Millisecond)
			if now-seen > (5 * time.Minute).Milliseconds() {
				testdb.Exec(t, db, "UPDATE login_sessions SET last_seen_at = $1 WHERE id = $2", now, s.ID)
			}
		})
		if got := writes(); got < 2 {
			t.Fatalf("對照組只寫了 %d 次，這個測試沒有意義", got)
		}
	})
	t.Run("只寫一次", func(t *testing.T) {
		before := writes()
		f.clock.Add(12 * time.Minute)
		testdb.Together(testdb.Workers, func(int) {
			want(t, "同時請求", f.authenticate(request("GET", s.Token, nil)), 200, "", false)
		})
		if got := writes() - before; got != 1 {
			t.Errorf("寫了 %d 次，應為 1 次", got)
		}
	})
	t.Run("別人占住資料列時不等待", func(t *testing.T) {
		f.clock.Add(6 * time.Minute)
		tx, err := db.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = tx.Rollback(t.Context()) }()
		if _, err := tx.Exec(t.Context(), "SELECT 1 FROM login_sessions WHERE id = $1 FOR UPDATE", s.ID); err != nil {
			t.Fatal(err)
		}
		var passed atomic.Int32
		done := make(chan struct{})
		go func() {
			defer close(done)
			testdb.Together(testdb.Workers, func(int) {
				if f.authenticate(request("GET", s.Token, nil)).Status == 200 {
					passed.Add(1)
				}
			})
		}()
		select {
		case <-done:
		case <-time.After(10 * time.Second):
			_ = tx.Rollback(t.Context()) // 放開鎖，讓卡住的請求結束
			<-done
			t.Fatal("請求在等別人的鎖")
		}
		if passed.Load() != testdb.Workers {
			t.Errorf("通過 %d 個，應為 %d 個", passed.Load(), testdb.Workers)
		}
	})
}

func TestRevoke(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	testdb.User(t, f.db, "u2")
	pool := f.db.Pool
	a, b, other := f.signIn(t, "u1", 0, nil), f.signIn(t, "u1", 0, nil), f.signIn(t, "u2", 0, nil)
	revoke := func(user, id string, expect bool) {
		t.Helper()
		if ok, err := f.RevokeSession(t.Context(), pool, user, id); err != nil || ok != expect {
			t.Errorf("撤銷 %s 得到 %v %v，應為 %v", id, ok, err, expect)
		}
	}
	revoke("u1", other.ID, false) // 不能撤銷別人的登入
	revoke("u1", "missing", false)
	revoke("u1", a.ID, true)
	revoke("u1", a.ID, false)
	get := func(s auth.Session) int { return f.authenticate(request("GET", s.Token, nil)).Status }
	if get(a) != 401 || get(b) != 200 || get(other) != 200 {
		t.Error("只應撤銷指定的那一筆")
	}
	if err := f.RevokeAllSessions(t.Context(), pool, "u1"); err != nil {
		t.Fatal(err)
	}
	if get(b) != 401 || get(other) != 200 {
		t.Error("撤銷全部只影響自己的登入")
	}
	if got := testdb.One[int64](t, f.db, "SELECT revoked_at FROM login_sessions WHERE id = $1", b.ID); got != start.UnixMilli() {
		t.Errorf("revoked_at 是 %d", got)
	}
}

func TestRevokeConcurrent(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	f := setup(t, db, nil)
	testdb.Warm(t, db, testdb.Workers)
	count := func(revoke func(id string) bool) int32 {
		id := f.signIn(t, "u1", 0, nil).ID
		var n atomic.Int32
		testdb.Together(testdb.Workers, func(int) {
			if revoke(id) {
				n.Add(1)
			}
		})
		return n.Load()
	}
	if n := count(func(id string) bool {
		found := testdb.One[int](t, db, "SELECT count(*) FROM login_sessions WHERE id = $1 AND revoked_at = 0", id)
		time.Sleep(20 * time.Millisecond)
		testdb.Exec(t, db, "UPDATE login_sessions SET revoked_at = 1 WHERE id = $1 AND revoked_at = 0", id)
		return found > 0
	}); n < 2 {
		t.Fatalf("對照組只有 %d 個成功，這個測試沒有意義", n)
	}
	if n := count(func(id string) bool {
		ok, err := f.RevokeSession(t.Context(), db.Pool, "u1", id)
		if err != nil {
			t.Error(err)
		}
		return ok
	}); n != 1 {
		t.Errorf("%d 個請求回報撤銷成功，應為 1 個", n)
	}
}

// 建立與撤銷跟著呼叫端的交易一起還原。
func TestSessionInsideTransaction(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	old := f.signIn(t, "u1", 0, nil)
	signer, err := f.Signer(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	var fresh auth.Session
	replace := func(fail error) error {
		return f.db.InTx(t.Context(), func(tx pgx.Tx) error {
			if err := f.RevokeAllSessions(t.Context(), tx, "u1"); err != nil {
				return err
			}
			var err error
			if fresh, err = signer.CreateSession(t.Context(), tx, request("POST", "", nil), "u1", 0); err != nil {
				return err
			}
			return fail
		})
	}
	status := func(s auth.Session) int { return f.authenticate(request("GET", s.Token, nil)).Status }
	stop := errors.New("還原")
	if err := replace(stop); !errors.Is(err, stop) {
		t.Fatal(err)
	}
	if status(old) != 200 || status(fresh) != 401 {
		t.Error("還原後，舊的登入應有效，新的不存在")
	}
	if err := replace(nil); err != nil {
		t.Fatal(err)
	}
	if status(old) != 401 || status(fresh) != 200 {
		t.Error("提交後，只有新的登入有效")
	}
}

func TestCreateSessionsConcurrent(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	f := setup(t, db, nil)
	testdb.User(t, db, "u1")
	testdb.Warm(t, db, testdb.Workers)
	testdb.Together(testdb.Workers, func(int) {
		s, err := f.CreateSession(t.Context(), request("POST", "", nil), "u1", 0)
		if err != nil {
			t.Error(err)
			return
		}
		want(t, "剛建立的登入", f.authenticate(request("GET", s.Token, nil)), 200, "", false)
	})
	if n := testdb.One[int](t, db, "SELECT count(DISTINCT token_hash) FROM login_sessions"); n != testdb.Workers {
		t.Errorf("建立 %d 筆，應為 %d 筆", n, testdb.Workers)
	}
}

func TestListSessions(t *testing.T) {
	f := setup(t, nil, nil)
	first := f.signIn(t, "u1", 0, map[string]string{"User-Agent": "AssetPilotApp (iOS)", "X-AssetPilot-Device-Id": appID})
	f.clock.Add(time.Second)
	second := f.signIn(t, "u1", 0, nil)
	f.signIn(t, "u2", 0, nil)
	gone := f.signIn(t, "u1", 0, nil)
	if _, err := f.RevokeSession(t.Context(), f.db.Pool, "u1", gone.ID); err != nil {
		t.Fatal(err)
	}
	list := func() []auth.SessionInfo {
		got, err := f.ListSessions(t.Context(), "u1", second.ID)
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	got := list()
	if len(got) != 2 {
		t.Fatalf("得到 %+v", got)
	}
	if want := (auth.SessionInfo{ID: second.ID, DeviceName: "未知裝置", LoginAt: start.UnixMilli() + 1000, IPAddress: "203.0.113.9", IsCurrent: true}); got[0] != want {
		t.Errorf("得到 %+v，應為 %+v", got[0], want)
	}
	if want := (auth.SessionInfo{ID: first.ID, DeviceName: "AssetPilot App（iOS） · ID abcdef12", LoginAt: start.UnixMilli(), IPAddress: "203.0.113.9", DeviceID: appID}); got[1] != want {
		t.Errorf("得到 %+v，應為 %+v", got[1], want)
	}
	// App 換票登入沿用瀏覽器的登入時間，時間相同時最近使用的在前面。
	for _, recent := range []string{first.ID, second.ID} {
		testdb.Exec(t, f.db, "UPDATE login_sessions SET login_at = 5, last_seen_at = CASE WHEN id = $1 THEN 7 ELSE 6 END WHERE user_id = 'u1'", recent)
		if got = list(); len(got) != 2 || got[0].ID != recent {
			t.Errorf("最近使用的是 %s，得到 %+v", recent, got)
		}
	}
	f.clock.Add(8 * day) // 瀏覽器的登入到期，App 的還有效
	if got = list(); len(got) != 1 || got[0].ID != first.ID {
		t.Errorf("到期的登入不列出，得到 %+v", got)
	}
}

// 標頭不是 UTF-8 時仍要能登入。
func TestSessionInvalidHeaderBytes(t *testing.T) {
	f := setup(t, nil, nil)
	s := f.signIn(t, "u1", 0, map[string]string{"User-Agent": "bad\xff\xfe", "X-Forwarded-For": "1.2.3.\xff"})
	if ua := testdb.One[string](t, f.db, "SELECT user_agent FROM login_sessions WHERE id = $1", s.ID); !strings.HasPrefix(ua, "bad") {
		t.Errorf("得到 %q", ua)
	}
}

// 登出時，過期的憑證仍能找到自己的登入紀錄，但簽章不對就不行。
func TestVerifyTokenAnyAge(t *testing.T) {
	f := setup(t, nil, nil)
	s := f.signIn(t, "u1", 0, nil)
	f.clock.Add(365 * day)
	if _, err := f.VerifyToken(t.Context(), s.Token); !errors.Is(err, jwt.ErrTokenExpired) {
		t.Errorf("應回報過期，得到 %v", err)
	}
	if c, err := f.VerifyTokenAnyAge(t.Context(), s.Token); err != nil || c.SessionID != s.ID || c.UserID != "u1" {
		t.Errorf("得到 %+v %v", c, err)
	}
	if _, err := f.VerifyTokenAnyAge(t.Context(), sameSignature(s.Token)); err == nil {
		t.Error("簽章不對仍要拒絕")
	}
}
