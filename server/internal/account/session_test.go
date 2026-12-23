package account_test

import (
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func active(t *testing.T, s *site, id string) bool {
	return testdb.One[int64](t, s.db, "SELECT revoked_at FROM login_sessions WHERE id = $1", id) == 0
}

func people(t *testing.T) *site {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "u2")
	return open(t, db, "")
}

func TestSessions(t *testing.T) {
	s := people(t)
	current, token := s.signIn(t, "u1")
	s.ms.Add(1000)
	other, otherToken := s.signIn(t, "u1")
	stranger, strangerToken := s.signIn(t, "u2")
	list := func(token string) string {
		var body struct {
			Sessions []struct {
				ID        string `json:"id"`
				IsCurrent bool   `json:"isCurrent"`
			} `json:"sessions"`
		}
		w := s.do("GET", "/api/account/sessions", token, "")
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		var out []string
		for _, item := range body.Sessions {
			mark := ""
			if item.IsCurrent {
				mark = "*"
			}
			out = append(out, item.ID+mark)
		}
		return strings.Join(out, ",")
	}
	if got := list(token); got != other+","+current+"*" {
		t.Errorf("清單是 %s", got)
	}

	// 別人的與不存在的裝置都回 ok，但什麼都不會改變。
	for _, id := range []string{stranger, "missing"} {
		w := s.do("DELETE", "/api/account/sessions/"+id, token, "")
		want(t, "撤銷 "+id, w, 200, `{"ok":true,"current":false}`)
		if w.Header().Get("Set-Cookie") != "" {
			t.Error("不應清掉 Cookie")
		}
	}
	if got := list(strangerToken); got != stranger+"*" {
		t.Errorf("別人的登入被影響：%s", got)
	}

	want(t, "撤銷另一台", s.do("DELETE", "/api/account/sessions/"+other, token, ""), 200, `{"ok":true,"current":false}`)
	want(t, "另一台立刻失效", s.do("GET", "/api/auth/me", otherToken, ""), 401, revoked)
	if got := list(token); got != current+"*" {
		t.Errorf("清單是 %s", got)
	}
	w := s.do("DELETE", "/api/account/sessions/"+current, token, "")
	want(t, "撤銷自己", w, 200, `{"ok":true,"current":true}`)
	if got := w.Header().Get("Set-Cookie"); got != cleared {
		t.Errorf("撤銷目前的裝置要清掉 Cookie：%q", got)
	}
	want(t, "自己立刻失效", s.do("GET", "/api/auth/me", token, ""), 401, revoked)
	// 只撤銷單一裝置，不動 token_version，否則其他裝置會一起被登出。
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM users WHERE token_version <> 0"); n != 0 {
		t.Errorf("改了 %d 位使用者的 token_version", n)
	}
}

func TestLogout(t *testing.T) {
	s := people(t)
	out := func(name, token string) {
		t.Helper()
		w := s.do("POST", "/api/auth/logout", token, "")
		want(t, name, w, 200, `{"ok":true}`)
		if got := w.Header().Values("Set-Cookie"); len(got) != 1 || got[0] != cleared {
			t.Errorf("%s：Set-Cookie 是 %q", name, got)
		}
	}
	mine, token := s.signIn(t, "u1")
	other, _ := s.signIn(t, "u1")
	stranger, _ := s.signIn(t, "u2")

	out("沒有 Cookie", "")
	out("亂填的 Cookie", "invalid")
	// 內容正確但簽章不對，不能拿來登出別人。
	header, rest, _ := strings.Cut(token, ".")
	payload, signature, _ := strings.Cut(rest, ".")
	flipped := "A"
	if signature[0] == 'A' {
		flipped = "B"
	}
	out("竄改的 Cookie", header+"."+payload+"."+flipped+signature[1:])
	if !active(t, s, mine) {
		t.Fatal("簽章不對卻撤銷了登入")
	}

	s.ms.Add((8 * 24 * time.Hour).Milliseconds()) // 超過 7 天的效期
	out("已過期", token)
	if active(t, s, mine) {
		t.Error("過期的登入也要能撤銷")
	}
	if !active(t, s, other) || !active(t, s, stranger) {
		t.Error("只能撤銷自己這一個登入")
	}
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM users WHERE token_version <> 0"); n != 0 {
		t.Errorf("登出不應改變 token_version，改了 %d 位", n)
	}
	out("重複登出", token)
}

// 同一個登入同時登出 20 次，都成功，撤銷時間只寫一次。
func TestConcurrentLogout(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "u1")
	s := open(t, db, "")
	id, token := s.signIn(t, "u1")
	other, _ := s.signIn(t, "u1")
	testdb.Exec(t, db, "CREATE TABLE revocations (id text)")
	testdb.Exec(t, db, `CREATE FUNCTION note_revocation() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN INSERT INTO revocations VALUES (NEW.id); RETURN NEW; END'`)
	testdb.Exec(t, db, "CREATE TRIGGER note AFTER UPDATE OF revoked_at ON login_sessions FOR EACH ROW EXECUTE FUNCTION note_revocation()")
	testdb.Warm(t, db, testdb.Workers)
	responses := testdb.Contend(t, db, s.Handler, func(int) *http.Request { return request("POST", "/api/auth/logout", token, "") })
	if got := testdb.Statuses(responses); got[200] != testdb.Workers {
		t.Errorf("回應 %v", got)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM revocations"); n != 1 || active(t, s, id) || !active(t, s, other) {
		t.Errorf("寫入 %d 次", n)
	}
}

// 資料庫連不上時仍回 ok 並清掉 Cookie，但其他需要登入的端點回 503，不登出使用者。
func TestLogoutDuringOutage(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	addr, cut := relay(t, db)
	s := open(t, db, addr)
	id, token := s.signIn(t, "u1")
	cut.Store(true)
	w := s.do("GET", "/api/account/sessions", token, "")
	if w.Code != 503 || w.Header().Get("Set-Cookie") != "" {
		t.Errorf("斷線時應回 503 且不清 Cookie：%d %q", w.Code, w.Header().Get("Set-Cookie"))
	}
	began := time.Now()
	w = s.do("POST", "/api/auth/logout", token, "")
	want(t, "斷線時登出", w, 200, `{"ok":true}`)
	if got := w.Header().Get("Set-Cookie"); got != cleared {
		t.Errorf("Set-Cookie 是 %q", got)
	}
	if waited := time.Since(began); waited > 6*time.Second {
		t.Errorf("等了 %s 才回應", waited)
	}
	if !active(t, s, id) {
		t.Error("資料庫斷線，不可能已經撤銷")
	}
}

// relay 站在程式和資料庫中間，cut 設為 true 之後所有連線都中斷。
func relay(t *testing.T, db *store.Store) (addr string, cut *atomic.Bool) {
	t.Helper()
	c := db.Pool.Config().ConnConfig
	l, err := new(net.ListenConfig).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = l.Close() })
	cut = new(atomic.Bool)
	copyUntilCut := func(to, from net.Conn) {
		buffer := make([]byte, 32<<10)
		for {
			_ = from.SetReadDeadline(time.Now().Add(10 * time.Millisecond))
			n, err := from.Read(buffer)
			if cut.Load() {
				break
			}
			if n > 0 {
				if _, err := to.Write(buffer[:n]); err != nil {
					break
				}
			}
			if timeout, ok := err.(net.Error); err != nil && (!ok || !timeout.Timeout()) { //nolint:errorlint // 直接來自 Read
				break
			}
		}
		_, _ = to.Close(), from.Close()
	}
	go func() {
		for {
			client, err := l.Accept()
			if err != nil {
				return
			}
			server, err := net.Dial("tcp", net.JoinHostPort(c.Host, fmt.Sprint(c.Port)))
			if err != nil || cut.Load() {
				_ = client.Close()
				if err == nil {
					_ = server.Close()
				}
				continue
			}
			go copyUntilCut(server, client)
			go copyUntilCut(client, server)
		}
	}()
	return l.Addr().String(), cut
}
