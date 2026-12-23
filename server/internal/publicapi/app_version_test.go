package publicapi

import (
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// bucket 是物件儲存的替身，不會真的連線。
type bucket func(*http.Request) (int, string, error)

func (bucket) SimulatesNetwork() {}
func (b bucket) RoundTrip(r *http.Request) (*http.Response, error) {
	status, body, err := b(r)
	if err != nil {
		return nil, err
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
}

func TestAppVersion(t *testing.T) {
	env := map[string]string{"MEGA_S4_BUCKET": "files", "MEGA_S4_PREFIX": "backups", "MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret"}
	get := func(env map[string]string, cookie string, b bucket) (int, string, string) {
		d := deps(env, nil)
		d.HTTP = &http.Client{Transport: b}
		rt := httpapi.NewRouter("app", http.NotFoundHandler())
		rt.Log = d.Log
		RegisterApp(rt, d)
		w := do(httpapi.Entry(httpapi.EntryOptions{Env: d.Env, Now: d.Now, Log: d.Log})(rt), "GET", "/api/app/version", cookie, "")
		return w.Code, w.Body.String(), w.Header().Get("Cache-Control")
	}
	requested := ""
	reply := func(status int, body string, err error) bucket {
		return func(r *http.Request) (int, string, error) { requested = r.URL.String(); return status, body, err }
	}
	const manifest = `{"version":"6.7.0","buildNumber":12345678901234567890,"apkUrl":"https://example.test/a.apk?x=1&y=2","notes":["新功能"]}`

	code, body, cache := get(env, "expired", reply(200, "\ufeff "+strings.ReplaceAll(manifest, ",", ",\n "), nil))
	if code != 200 || body != manifest || cache != "public, max-age=60" {
		t.Errorf("得到 %d %s %s", code, body, cache)
	}
	if requested != "https://s3.eu-central-1.s4.mega.io/files/downloads/app-version.json" {
		t.Errorf("讀取 %s，應在 bucket 最上層", requested)
	}
	if code, _, _ := get(env, "", reply(200, manifest, nil)); code != 401 {
		t.Errorf("沒有 Cookie 應由入口擋下，得到 %d", code)
	}
	for _, c := range []struct {
		status int
		body   string
		err    error
		code   int
		detail string
	}{
		{404, "<Error><Code>NoSuchKey</Code></Error>", nil, 404, "S3 讀取失敗（HTTP 404）：NoSuchKey"},
		{403, "<Error><Code>AccessDenied</Code></Error>", nil, 502, "S3 讀取失敗（HTTP 403）：AccessDenied"},
		{200, "<html>", nil, 502, "App 版本資訊不是有效的 JSON"},
		{0, "", errors.New("refused"), 502, ""},
	} {
		code, body, cache := get(env, "x", reply(c.status, c.body, c.err))
		if code != c.code || !strings.HasPrefix(body, `{"error":"尚無已發布的 App 版本","detail":"`+c.detail) || cache != "" {
			t.Errorf("%d 得到 %d %s", c.status, code, body)
		}
	}
	code, body, _ = get(nil, "x", reply(200, manifest, nil))
	if want := `{"error":"MEGA S4 尚未設定，無法取得 App 版本資訊","missing":["MEGA_S4_ACCESS_KEY_ID","MEGA_S4_SECRET_ACCESS_KEY","MEGA_S4_BUCKET"]}`; code != 503 || body != want {
		t.Errorf("得到 %d %s", code, body)
	}
}
