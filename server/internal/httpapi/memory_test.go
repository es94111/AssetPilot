package httpapi

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
)

func at(ms int64) time.Time { return time.UnixMilli(ms) }

// 對應 tests/lib/ttlCooldown.test.ts。
func TestCooldown(t *testing.T) {
	c := NewCooldown(time.Second, 10)
	if !c.TryAcquire("a", at(100)) || c.TryAcquire("a", at(500)) || !c.TryAcquire("a", at(1100)) || c.Size(at(1100)) != 1 {
		t.Error("冷卻時間內只能放行一次，剛好到期就恢復")
	}
	c = NewCooldown(time.Second, 3)
	for i, k := range []string{"a", "b", "c", "d", "a"} {
		if !c.TryAcquire(k, at(int64(i*10))) {
			t.Errorf("%s 應放行；滿了要移除最舊的", k)
		}
		if n := c.Size(at(int64(i * 10))); n > 3 {
			t.Errorf("超過上限：%d", n)
		}
	}
	if c.Size(at(1040)) != 0 || !c.TryAcquire("fresh", at(1041)) || c.Size(at(1041)) != 1 {
		t.Error("過期的要清掉")
	}
	c.Clear()
	if c.Size(at(1041)) != 0 {
		t.Error("Clear 沒有清空")
	}
	race := NewCooldown(time.Hour, 10)
	var won atomic.Int64
	together(20, func(int) {
		if race.TryAcquire("k", at(0)) {
			won.Add(1)
		}
	})
	if won.Load() != 1 {
		t.Errorf("同時搶同一個 key 有 %d 個成功", won.Load())
	}
}

func together(n int, fn func(int)) {
	var wg sync.WaitGroup
	for i := range n {
		wg.Go(func() { fn(i) })
	}
	wg.Wait()
}

func TestTTLMap(t *testing.T) {
	now := at(0)
	m := NewTTLMap[string, int](time.Minute, 3, func() time.Time { return now })
	m.Set("a", 1)
	now = at(60_000)
	if v, ok := m.Get("a"); !ok || v != 1 {
		t.Error("剛好到期仍有效，與 Node 的 > 比較相同")
	}
	now = at(60_001)
	if _, ok := m.Get("a"); ok || m.Len() != 0 {
		t.Error("過期要刪除")
	}
	for i := range 5 {
		now = now.Add(time.Second)
		m.Set(strconv.Itoa(i), i)
	}
	if _, ok := m.Get("1"); ok || m.Len() != 3 {
		t.Errorf("超過上限要移除最舊的，剩 %d 筆", m.Len())
	}
	m.Set("4", 40)
	if v, _ := m.Get("4"); v != 40 || m.Len() != 3 {
		t.Error("覆寫不應擠掉其他資料")
	}
	var won atomic.Int64
	together(20, func(int) {
		if _, ok := m.Take("4"); ok {
			won.Add(1)
		}
	})
	if won.Load() != 1 {
		t.Errorf("一次性憑證被用了 %d 次", won.Load())
	}
}

// 以下對應 tests/lib/apiRateLimit.test.ts。
func TestSlidingLimiter(t *testing.T) {
	l := NewSlidingLimiter(Rule{3, time.Minute}, 10)
	for i := range 3 {
		if d := l.Check("k", at(1_000_000+int64(i))); !d.Allowed || d.Remaining != 2-i || d.RetryAfter != 0 || d.ResetAt != at(1_060_000) {
			t.Errorf("第 %d 次：%+v", i+1, d)
		}
	}
	if d := l.Check("k", at(1_000_003)); d.Allowed || d.Remaining != 0 || d.RetryAfter != 60 || d.ResetAt != at(1_060_000) {
		t.Errorf("滿額：%+v", d)
	}
	if d := l.Check("other", at(1_000_003)); !d.Allowed {
		t.Error("不同 key 互不影響")
	}

	l = NewSlidingLimiter(Rule{2, time.Second}, 10)
	for _, c := range []struct {
		ms   int64
		want bool
	}{{0, true}, {1, true}, {2, false}, {999, false}, {1000, true}, {1000, false}, {1001, true}} {
		if d := l.Check("k", at(c.ms)); d.Allowed != c.want {
			t.Errorf("第 %d 毫秒得到 %v；被拒的不計入，時間到要恢復", c.ms, d.Allowed)
		}
	}

	l = NewSlidingLimiter(Rule{1, time.Minute}, 10)
	if !l.Peek("k", at(1)).Allowed || !l.Peek("k", at(2)).Allowed || !l.Check("k", at(3)).Allowed || l.Peek("k", at(4)).Allowed {
		t.Error("Peek 不應消耗額度")
	}

	l = NewSlidingLimiter(Rule{5, time.Minute}, 10)
	for i := range 50 {
		l.Check(fmt.Sprint(i), at(1000+int64(i)))
	}
	if l.Keys() != 10 || l.Peek("49", at(1100)).Remaining != 4 || l.Peek("39", at(1100)).Remaining != 5 {
		t.Errorf("剩 %d 個 key，應留下最新的 10 個", l.Keys())
	}

	l = NewSlidingLimiter(Rule{50, time.Minute}, 10)
	var passed atomic.Int64
	together(20, func(int) {
		for range 10 {
			if l.Check("k", at(0)).Allowed {
				passed.Add(1)
			}
		}
	})
	if passed.Load() != 50 {
		t.Errorf("同時送出時通過 %d 次，應為 50 次", passed.Load())
	}
}

func TestAPILimits(t *testing.T) {
	if r := DefaultAPIRules(); r != (APIRules{Rule{600, 5 * time.Minute}, Rule{120, 5 * time.Minute}, Rule{1200, 5 * time.Minute}}) {
		t.Errorf("預設額度 %+v", r)
	}
	l := NewAPILimits(APIRules{TokenRead: Rule{100, time.Minute}, TokenWrite: Rule{2, time.Minute}, IP: Rule{3, time.Minute}})
	for i, want := range []bool{true, true, false} {
		if d := l.CheckToken("t1", "accounts:write", at(int64(i))); d.Allowed != want {
			t.Errorf("寫入第 %d 次：%+v", i+1, d)
		}
	}
	if !l.CheckToken("t1", "accounts:read", at(3)).Allowed || !l.CheckToken("t2", "accounts:write", at(3)).Allowed {
		t.Error("讀取額度與其他權杖要獨立")
	}
	for i, want := range []bool{true, true, true, false} {
		if d := l.CheckIP("203.0.113.9", at(int64(i))); d.Allowed != want {
			t.Errorf("IP 第 %d 次：%+v", i+1, d)
		}
	}
	if !l.CheckIP("203.0.113.10", at(3)).Allowed {
		t.Error("不同 IP 要獨立")
	}
	for scope, want := range map[string]bool{
		"transactions:write": true, "accounts:write": true, "categories:write": true, "invoices:write": true, "invoices:sync": true,
		"invoices:settings:write": true, "webhooks:manage": true, "invoices:read": false, "transactions:read": false, "": false,
	} {
		if IsWriteScope(scope) != want {
			t.Errorf("%s 分類錯誤", scope)
		}
	}
	denied := l.CheckIP("203.0.113.9", at(4)).Headers()
	if denied.Get("Ratelimit-Limit") != "3" || denied.Get("Ratelimit-Remaining") != "0" || denied.Get("Retry-After") != "60" {
		t.Errorf("%v", denied)
	}
	if h := l.CheckIP("x", at(4)).Headers(); h.Get("Ratelimit-Remaining") != "2" || slices.Contains(h.Values("Retry-After"), "0") || len(h) != 2 {
		t.Errorf("放行時沒有 Retry-After：%v", h)
	}
}

func TestTurnstile(t *testing.T) {
	var form url.Values
	status, reply := 200, ""
	cloudflare := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = r.ParseForm()
		form = r.PostForm
		w.WriteHeader(status)
		_, _ = io.WriteString(w, reply)
	}))
	defer cloudflare.Close()
	verifier := func(site, secret string) *Turnstile {
		v := NewTurnstile(config.FromMap(map[string]string{"CLOUDFLARE_TURNSTILE_SITE_KEY": site, "CLOUDFLARE_TURNSTILE_SECRET_KEY": secret}), cloudflare.Client())
		if v.endpoint != "https://challenges.cloudflare.com/turnstile/v0/siteverify" {
			t.Fatalf("正式網址 %s", v.endpoint)
		}
		v.endpoint = cloudflare.URL
		return v
	}
	for _, c := range []struct {
		status       int
		reply, token string
		want         string
	}{
		{200, `{"success":true}`, "t", ""},
		{200, `{"success":true,"action":"login"}`, "t", ""},
		{200, `{"success":true,"action":"register"}`, "t", "真人驗證用途不符，請重新確認"},
		{200, `{"success":false,"error-codes":["timeout-or-duplicate"]}`, "t", "真人驗證失敗，請重新確認"},
		{200, `not json`, "t", "真人驗證失敗，請重新確認"},
		{500, `{"success":true}`, "t", "真人驗證失敗，請重新確認"},
		{200, `{"success":true}`, "", "請先完成真人驗證"},
	} {
		status, reply = c.status, c.reply
		if got := verifier("site", "secret").Verify(t.Context(), c.token, "203.0.113.7", "login"); got != c.want {
			t.Errorf("%+v 得到 %q", c, got)
		}
	}
	if form.Get("secret") != "secret" || form.Get("response") != "t" || form.Get("remoteip") != "203.0.113.7" {
		t.Errorf("送出的內容 %v", form)
	}
	status, reply = 200, `{"success":true,"action":"x"}`
	if got := verifier("", "secret").Verify(t.Context(), "t", "unknown", ""); got != "" || form.Has("remoteip") {
		t.Errorf("不知道來源時不送 remoteip：%q %v", got, form)
	}
	if got := verifier("site", "").Verify(t.Context(), "t", "", ""); got != "Turnstile 尚未設定完成" {
		t.Errorf("%q", got)
	}
	for _, c := range []struct {
		v                   *Turnstile
		configured, partial bool
	}{{verifier("a", "b"), true, true}, {verifier("a", ""), false, true}, {verifier("", "b"), false, true}, {verifier("", ""), false, false}} {
		if c.v.Configured() != c.configured || c.v.Partial() != c.partial {
			t.Errorf("%+v", c.v)
		}
	}
	down := verifier("site", "secret")
	cloudflare.Close()
	if got := down.Verify(t.Context(), "t", "", ""); got != "真人驗證服務暫時無法使用，請稍後再試" {
		t.Errorf("%q", got)
	}
}
