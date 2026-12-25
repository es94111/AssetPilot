package appauth

import (
	"encoding/base64"
	"errors"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type clock struct{ ms atomic.Int64 }

func (c *clock) Now() time.Time      { return time.UnixMilli(c.ms.Load()) }
func (c *clock) Add(d time.Duration) { c.ms.Add(d.Milliseconds()) }

func newClock() *clock {
	c := new(clock)
	c.ms.Store(1_798_000_000_123)
	return c
}

func service(c *clock) *Service {
	return From(&core.Deps{Env: config.FromMap(nil), Now: c.Now})
}

var u1 = auth.Identity{ActorID: "u1", SessionID: "s1", TokenVersion: 3}

func TestExchangeRequiresJSON(t *testing.T) {
	s := service(newClock())
	for _, c := range []struct {
		types []string
		want  int
	}{
		{nil, 415},
		{[]string{"text/plain; note=\"application/json\""}, 415},
		{[]string{"application/jsonp"}, 415},
		{[]string{"application/json; charset"}, 415},
		{[]string{"application/json", "text/plain"}, 415},
		{[]string{"application/json"}, 401},
		{[]string{"Application/JSON; charset=utf-8"}, 401},
	} {
		// 合法的 JSON 會進入票券檢查，沒有裝置代碼時回 401 且票券作廢。
		id := s.issueTicket(u1, "device")
		r := httptest.NewRequest("POST", "/api/app/auth-ticket/exchange", strings.NewReader(`{"ticket":"`+id+`"}`))
		r.Header["Content-Type"] = c.types
		_, err := s.exchange(r)
		if rejection, ok := errors.AsType[*httpapi.RejectError](err); !ok || rejection.Response.Status != c.want {
			t.Errorf("Content-Type %q：得到 %v，應為 %d", c.types, err, c.want)
		}
		if redeem(s, id, "device") != (c.want == 415) {
			t.Errorf("Content-Type %q：只有進入票券檢查才會消耗票券", c.types)
		}
	}
}

func redeem(s *Service, id, device string) bool {
	_, ok := s.consumeTicket(id, device)
	return ok
}

// 對應 tests/lib/authzEnforcement.test.ts 的 App auth-ticket 案例。
func TestTicketBoundToDevice(t *testing.T) {
	s := service(newClock())
	for _, wrong := range []string{"wrong", ""} {
		id := s.issueTicket(u1, "device-1")
		if redeem(s, id, wrong) {
			t.Errorf("裝置代碼 %q 不符，卻可以兌換", wrong)
		}
		if redeem(s, id, "device-1") {
			t.Errorf("裝置代碼 %q 不符之後票券應作廢", wrong)
		}
	}
	id := s.issueTicket(u1, "device-1")
	if raw, err := base64.RawURLEncoding.DecodeString(id); err != nil || len(raw) != 32 {
		t.Errorf("票券應是 32 位元組的 base64url：%q", id)
	}
	if got, ok := s.consumeTicket(id, "device-1"); !ok || got.userID != "u1" || got.sessionID != "s1" || got.tokenVersion != 3 {
		t.Errorf("得到 %+v", got)
	}
	if redeem(s, id, "device-1") {
		t.Error("第二次使用應該失敗")
	}
	if redeem(s, "", "") || redeem(s, "unknown", "device-1") {
		t.Error("不存在的票券不應可用")
	}
}

func TestExpiry(t *testing.T) {
	c := newClock()
	s := service(c)
	for _, limit := range []struct {
		name string
		ttl  time.Duration
		use  func() func() bool
	}{
		{"票券", 2 * time.Minute, func() func() bool {
			id := s.issueTicket(u1, "d")
			return func() bool { return redeem(s, id, "d") }
		}},
		{"代碼", 10 * time.Minute, func() func() bool {
			nonce := s.IssueNonce()
			return func() bool { return s.ConsumeNonce(nonce) }
		}},
	} {
		use := limit.use()
		c.Add(limit.ttl)
		if !use() {
			t.Errorf("%s剛好到期時仍可使用", limit.name)
		}
		use = limit.use()
		c.Add(limit.ttl + time.Millisecond)
		if use() {
			t.Errorf("%s過期 1 毫秒仍可使用", limit.name)
		}
	}
}

func TestNonceSingleUse(t *testing.T) {
	s := service(newClock())
	nonce := s.IssueNonce()
	if raw, err := base64.RawURLEncoding.DecodeString(nonce); err != nil || len(raw) != 24 {
		t.Errorf("代碼應是 24 位元組的 base64url：%q", nonce)
	}
	if s.ConsumeNonce("short") || s.ConsumeNonce(nonce+"x") || !s.ConsumeNonce(nonce) || s.ConsumeNonce(nonce) {
		t.Error("代碼只能用一次，而且要完全相符")
	}
}

// CON-07：對照組用「先讀取、再刪除」的寫法，證明同時兌換確實會重複成功。
func TestConcurrentConsume(t *testing.T) {
	s := service(newClock())
	count := func(use func() bool) int64 {
		var ok atomic.Int64
		testdb.Together(testdb.Workers, func(int) {
			if use() {
				ok.Add(1)
			}
		})
		return ok.Load()
	}
	id := s.issueTicket(u1, "d")
	if n := count(func() bool {
		_, found := s.tickets.Get(id)
		time.Sleep(20 * time.Millisecond)
		s.tickets.Take(id)
		return found
	}); n < 2 {
		t.Errorf("對照組只成功 %d 次，這個測試抓不到問題", n)
	}
	id, nonce := s.issueTicket(u1, "d"), s.IssueNonce()
	if n := count(func() bool { return redeem(s, id, "d") }); n != 1 {
		t.Errorf("同一張票券成功 %d 次", n)
	}
	if n := count(func() bool { return s.ConsumeNonce(nonce) }); n != 1 {
		t.Errorf("同一個代碼成功 %d 次", n)
	}
}
