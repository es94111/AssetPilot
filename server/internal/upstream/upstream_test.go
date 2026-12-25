package upstream

import (
	"context"
	"errors"
	"io"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestSyntaxMessageMatchesV8(t *testing.T) {
	for _, c := range golden.Load[struct{ Text, Message string }](t, "upstream-errors") {
		client := respond(200, c.Text)
		_, err := GetJSON(t.Context(), client, time.Second, "https://quotes.example.test/", nil)
		if err == nil || err.Error() != c.Message {
			t.Errorf("%q 得到 %v，應為 %s", c.Text, err, c.Message)
		}
	}
}

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func respond(status int, body string) *http.Client {
	return &http.Client{Transport: roundTrip(func(*http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}, nil
	})}
}

func TestGetErrors(t *testing.T) {
	const address = "https://fx.example.test/v6/secret-key/latest"
	get := func(client *http.Client) error {
		_, err := GetJSON(t.Context(), client, 50*time.Millisecond, address, map[string]string{"User-Agent": "Mozilla/5.0"})
		return err
	}
	var status StatusError
	if err := get(respond(503, "{}")); !errors.As(err, &status) || status != 503 || err.Error() != "HTTP 503" {
		t.Errorf("得到 %v", err)
	}
	refused := &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
		if r.Header.Get("User-Agent") != "Mozilla/5.0" {
			t.Error("沒有送出指定的標頭")
		}
		return nil, errors.New("connection refused")
	})}
	err := get(refused)
	if err == nil || err.Error() != "fetch failed" || errors.Unwrap(err).Error() != "connection refused" {
		t.Errorf("得到 %v，原因 %v。原因不能帶網址，匯率服務的金鑰在裡面", err, errors.Unwrap(err))
	}
	slow := &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
		<-r.Context().Done()
		return nil, r.Context().Err()
	})}
	if err := get(slow); err == nil || err.Error() != "The operation was aborted due to timeout" {
		t.Errorf("得到 %v", err)
	}
	if v, err := GetJSON(t.Context(), respond(200, "\ufeff{\"a\":1,\"a\":2}"), time.Second, address, nil); err != nil || v.(map[string]any)["a"] != 2.0 {
		t.Errorf("應略過 BOM，重複欄位取最後一個：%v %v", v, err)
	}
}

func TestGetRedirectPolicy(t *testing.T) {
	const address = "https://fx.example.test/v6/test-key/latest"
	for _, location := range []string{
		"https://other.example.test/quotes", "http://fx.example.test/quotes",
		"https://fx.example.test:8443/quotes", "https://user@fx.example.test/quotes", "/quotes",
	} {
		calls := 0
		client := &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			calls++
			if calls == 1 {
				return &http.Response{StatusCode: 302, Header: http.Header{"Location": {location}}, Body: http.NoBody}, nil
			}
			if r.Header.Get("Referer") != "" {
				t.Error("轉址不應把含有金鑰的網址寫入 Referer")
			}
			return &http.Response{StatusCode: 200, Body: http.NoBody}, nil
		})}
		_, err := Get(t.Context(), client, time.Second, address, nil)
		if location == "/quotes" {
			if err != nil || calls != 2 {
				t.Errorf("同一來源的轉址應成功，請求 %d 次，得到 %v", calls, err)
			}
		} else if calls != 1 || !errors.Is(err, StatusError(302)) {
			t.Errorf("轉址至 %s 時請求 %d 次，得到 %v", location, calls, err)
		}
		if client.CheckRedirect != nil {
			t.Error("改動了共用的 HTTP 用戶端")
		}
	}
}

func TestGetRespectsStricterRedirectPolicy(t *testing.T) {
	calls := 0
	client := &http.Client{
		Transport: roundTrip(func(*http.Request) (*http.Response, error) {
			calls++
			if calls > 1 {
				return &http.Response{StatusCode: 204, Body: http.NoBody}, nil
			}
			return &http.Response{StatusCode: 307, Header: http.Header{"Location": {"/elsewhere"}}, Body: http.NoBody}, nil
		}),
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	if _, err := Get(t.Context(), client, time.Second, "https://quotes.example.test/", nil); calls != 1 || !errors.Is(err, StatusError(307)) {
		t.Errorf("共用用戶端已禁止轉址，請求 %d 次，得到 %v", calls, err)
	}
}

// 20 個人同時要同一份資料，只抓一次，每個人都拿到結果。
func TestLoadFetchesOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		c := NewCache[int](time.Minute, 10, time.Now)
		var calls atomic.Int64
		load := func(key string) (int, error) {
			return c.Load(t.Context(), key, func(context.Context) (int, time.Time, error) {
				time.Sleep(time.Second)
				return int(calls.Add(1)), time.Now().Add(10 * time.Second), nil
			})
		}
		var wg sync.WaitGroup
		for range 20 {
			wg.Go(func() {
				if v, err := load("a"); v != 1 || err != nil {
					t.Errorf("得到 %d %v", v, err)
				}
			})
		}
		wg.Wait()
		if v, _ := load("b"); v != 2 {
			t.Errorf("不同的 key 應各抓一次，得到 %d", v)
		}
		time.Sleep(9*time.Second - time.Millisecond) // a 只剩 1 毫秒
		if v, _ := load("a"); v != 1 {
			t.Errorf("還沒到期就重抓，得到 %d", v)
		}
		time.Sleep(time.Millisecond)
		if v, _ := load("a"); v != 3 {
			t.Errorf("剛好到期應重抓，得到 %d", v)
		}
		for i := range 30 {
			_, _ = load(strings.Repeat("k", i+1))
		}
		if n := c.items.Len(); n > 10 {
			t.Errorf("快取有 %d 筆，超過上限", n)
		}
	})
}

// 失敗與沒有期限的結果都不快取。第一個人離開時，其他人仍要拿到結果。
func TestLoadFailuresAndCancel(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		c := NewCache[int](time.Minute, 10, time.Now)
		calls := 0
		for range 2 {
			_, err := c.Load(t.Context(), "bad", func(context.Context) (int, time.Time, error) {
				calls++
				return 0, time.Now().Add(time.Minute), errors.New("失敗")
			})
			if err == nil {
				t.Error("應回傳錯誤")
			}
		}
		if calls != 2 {
			t.Errorf("失敗的結果被快取，只抓了 %d 次", calls)
		}
		leader, leave := context.WithCancel(t.Context())
		slow := func(ctx context.Context) (int, time.Time, error) {
			time.Sleep(time.Second)
			return 7, time.Time{}, ctx.Err()
		}
		go func() { _, _ = c.Load(leader, "x", slow) }()
		synctest.Wait()
		leave()
		impatient, stop := context.WithTimeout(t.Context(), time.Millisecond)
		defer stop()
		if _, err := c.Load(impatient, "x", slow); !errors.Is(err, context.DeadlineExceeded) {
			t.Errorf("等待的人離開應立刻回傳，得到 %v", err)
		}
		if v, err := c.Load(t.Context(), "x", slow); v != 7 || err != nil {
			t.Errorf("得到 %d %v", v, err)
		}
	})
}

func TestPanicReleasesWaiters(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var once Once[int]
		go func() {
			defer func() { _ = recover() }()
			_, _ = once.Do(t.Context(), "x", func(context.Context) (int, error) { time.Sleep(time.Second); panic("壞掉") })
		}()
		synctest.Wait()
		if _, err := once.Do(t.Context(), "x", nil); err == nil {
			t.Error("等待的人應拿到錯誤")
		}
		if v, err := once.Do(t.Context(), "x", func(context.Context) (int, error) { return 1, nil }); v != 1 || err != nil {
			t.Errorf("之後應可以重試，得到 %d %v", v, err)
		}
	})
}
