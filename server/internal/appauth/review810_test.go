package appauth_test

import (
	"bytes"
	"encoding/json"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const phoneOrigin = "https://asset.shao.one" // 只是標頭的文字，測試不會連線

// 8.1.0 審查：照 v8.0.0 App 的 _headers 送出的請求，經過真正的 TCP 連線與完整入口都要能用。
func TestReview810InstalledApp(t *testing.T) {
	t.Parallel()
	for _, c := range []struct{ name, allowed string }{
		{"有設定 ALLOWED_ORIGINS", phoneOrigin}, {"清單有多個來源", "https://other.example, " + phoneOrigin}, {"只設定 APP_URL", ""},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			testdb.User(t, db, "u1")
			a := testapp.New(t, db, testapp.Options{Env: map[string]string{"NODE_ENV": "production", "ALLOWED_ORIGINS": c.allowed, "APP_URL": phoneOrigin}})
			server := httptest.NewServer(a.Handler)
			defer server.Close()
			cookie := ""
			do := func(method, path, kind string, body []byte, change func(http.Header)) (int, []byte, http.Header) {
				t.Helper()
				r, err := http.NewRequestWithContext(t.Context(), method, server.URL+path, bytes.NewReader(body))
				if err != nil {
					t.Fatal(err)
				}
				// 正式站前面的代理會帶上這兩個標頭。
				r.Host = "asset.shao.one"
				r.Header.Set("X-Forwarded-Proto", "https")
				r.Header.Set("Origin", phoneOrigin)
				r.Header.Set("User-Agent", "AssetPilot-App/8.0.0 (iOS)")
				r.Header.Set("X-AssetPilot-Device-Id", "test-device-0001")
				if kind != "" {
					r.Header.Set("Content-Type", kind)
				}
				if cookie != "" {
					r.Header.Set("Cookie", cookie)
				}
				if change != nil {
					change(r.Header)
				}
				res, err := http.DefaultClient.Do(r)
				if err != nil {
					t.Fatal(err)
				}
				defer func() { _ = res.Body.Close() }()
				b, _ := io.ReadAll(res.Body)
				return res.StatusCode, b, res.Header
			}
			const jsonKind = "application/json; charset=utf-8" // package:http 會自己補上 charset
			send := func(method, path string, body any, want int) map[string]any {
				t.Helper()
				var raw []byte
				kind := ""
				if body != nil {
					raw, _ = json.Marshal(body)
					kind = jsonKind
				}
				status, b, _ := do(method, path, kind, raw, nil)
				if status != want {
					t.Errorf("%s %s：得到 %d %s", method, path, status, b)
				}
				var out map[string]any
				_ = json.Unmarshal(b, &out)
				return out
			}

			// 網頁登入後發票券，App 換成自己的登入。
			web := a.Request("u1", "POST", "/api/app/auth-ticket?deviceNonce=n1", nil, "Origin", phoneOrigin, "X-Forwarded-Proto", "https")
			web.Host = "asset.shao.one"
			w := httptest.NewRecorder()
			a.Handler.ServeHTTP(w, web)
			var issued map[string]string
			if err := json.Unmarshal(w.Body.Bytes(), &issued); err != nil || w.Code != 200 {
				t.Fatalf("票券：%d %s", w.Code, w.Body)
			}
			raw, _ := json.Marshal(map[string]string{"ticket": issued["ticket"], "deviceNonce": "n1"})
			status, b, header := do("POST", "/api/app/auth-ticket/exchange", jsonKind, raw, nil)
			set, err := http.ParseSetCookie(header.Get("Set-Cookie"))
			if status != 200 || err != nil {
				t.Fatalf("換票：%d %s", status, b)
			}
			cookie = "authToken=" + set.Value

			send("GET", "/api/auth/me", nil, 200)
			send("POST", "/api/accounts", map[string]any{"name": "銀行", "initialBalance": 0, "currency": "TWD"}, 201)
			account := send("POST", "/api/accounts", map[string]any{"name": "現金", "initialBalance": 0, "currency": "TWD"}, 201)
			if id, _ := account["id"].(string); id != "" {
				send("DELETE", "/api/accounts/"+id, nil, 200) // 沒有內容也沒有 Content-Type
			}
			ledger := send("POST", "/api/ledgers", map[string]any{"name": "共用"}, 201)
			if id, _ := ledger["id"].(string); id != "" {
				raw, _ := json.Marshal(map[string]any{"name": "共用現金", "initialBalance": 0, "currency": "TWD"})
				if status, b, _ := do("POST", "/api/accounts", jsonKind, raw, func(h http.Header) { h.Set("X-Ledger-Id", id) }); status != 201 {
					t.Errorf("共用帳本寫入：%d %s", status, b)
				}
			}
			send("PUT", "/api/account/settings/display-name", map[string]any{"displayName": "小明"}, 200)
			// 照片上傳是 multipart。交易不存在回 404，代表已經通過來源檢查。
			var form bytes.Buffer
			mw := multipart.NewWriter(&form)
			part, _ := mw.CreateFormFile("photos", "a.png")
			_, _ = part.Write([]byte("x"))
			_ = mw.Close()
			if status, b, _ := do("POST", "/api/transactions/none/attachments", mw.FormDataContentType(), form.Bytes(), nil); status == 403 || status == 415 || status >= 500 {
				t.Errorf("上傳照片：%d %s", status, b)
			}
			// 登入中的瀏覽器：沒有 Origin 只有完整 Referer 的寫入。
			raw, _ = json.Marshal(map[string]any{"displayName": "小華"})
			if status, b, _ := do("PUT", "/api/account/settings/display-name", "application/json", raw, func(h http.Header) {
				h.Del("Origin")
				h.Set("Referer", phoneOrigin+"/settings/account?ids=a,b")
			}); status != 200 {
				t.Errorf("只有 Referer：%d %s", status, b)
			}
			send("POST", "/api/auth/logout", nil, 200)
			send("GET", "/api/auth/me", nil, 401)
		})
	}
}
