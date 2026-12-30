// Package oauthlogin 處理 Google 登入，以及帳號的綁定與解除綁定。
//
// 對應 lib/googleOAuthState.ts 與六個路由。Google 可以用已驗證的信箱登入既有帳號並順便綁定。
// Apple 原生與網頁授權使用獨立的一次性 state。
package oauthlogin

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/login"
)

const (
	maxBody     = 10 << 20 // 與入口的上限相同
	maxReply    = 1 << 20
	callTimeout = 10 * time.Second
)

// Service 保管還沒用掉的 state。整個程式共用一份。
type Service struct {
	d         *core.Deps
	turnstile *httpapi.Turnstile
	google    *states
	apple     *states
}

// From 取得共用的 Service。發出和使用 state 一定要用同一份。
func From(d *core.Deps) *Service { return core.Shared(d, build) }

func build(d *core.Deps) *Service {
	return &Service{d: d, turnstile: httpapi.NewTurnstile(d.Env, d.HTTP), google: newStates(d.Now), apple: newStates(d.Now)}
}

// RegisterLogin 登記 login 群組裡的 Google 登入。
func RegisterLogin(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("login", "GET /api/auth/google/state", s.googleState)
	rt.API("login", "POST /api/auth/google", s.googleLogin)
	if config.AppleLogin(d.Env).NativeEnabled() {
		rt.API("login", "GET /api/auth/apple/state", s.appleState)
		rt.API("login", "POST /api/auth/apple", s.appleLogin)
	}
	rt.API("login", "POST /api/auth/apple/start", s.appleStart)
	rt.API("login", "POST /api/auth/apple/callback", s.appleCallback)
}

// RegisterAccount 登記 account 群組裡的綁定與解除綁定。
func RegisterAccount(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("account", "POST /api/account/link-google", d.Access.User(s.linkGoogle))
	rt.API("account", "POST /api/account/unlink-google", d.Access.User(s.unlink(login.Google, "尚未綁定 Google 帳號", "success")))
	rt.API("account", "DELETE /api/account/settings/google", d.Access.User(s.unlink(login.Google, "尚未綁定 Google 帳號", "ok")))
	if config.AppleLogin(d.Env).NativeEnabled() {
		rt.API("account", "POST /api/account/link-apple", d.Access.User(s.linkApple))
	}
	rt.API("account", "POST /api/account/link-apple/start", d.Access.User(s.linkAppleStart))
	rt.API("account", "POST /api/account/unlink-apple", d.Access.User(s.unlink(login.Apple, "尚未綁定 Apple 帳號", "success")))
}

// 這兩個錯誤的文字會顯示給使用者。errFetch 與 Node 的 fetch 連線失敗時相同。
var (
	errFetch = errors.New("fetch failed")
	errReply = errors.New("回應格式不正確")
)

// call 送出一個對外請求。會連外，不可在資料庫交易裡呼叫。
//
// 標準庫的連線錯誤會附上完整網址，link-google 的網址帶有使用者的憑證，
// 所以紀錄只留主機名稱與底層原因，回傳的錯誤則是固定文字。
func (s *Service) call(ctx context.Context, req *http.Request) (int, []byte, error) {
	ctx, cancel := context.WithTimeout(ctx, callTimeout)
	defer cancel()
	res, err := s.d.HTTP.Do(req.WithContext(ctx))
	if err == nil {
		defer func() { _ = res.Body.Close() }()
		var body []byte
		if body, err = io.ReadAll(io.LimitReader(res.Body, maxReply)); err == nil {
			return res.StatusCode, body, nil
		}
	}
	if wrapped := (*url.Error)(nil); errors.As(err, &wrapped) {
		err = wrapped.Err
	}
	s.d.Log.Warn("第三方登入服務連線失敗", "host", req.URL.Host, "err", err)
	return 0, nil, errFetch
}

// callJSON 對應 fetch 之後的 res.json()。
func (s *Service) callJSON(ctx context.Context, req *http.Request) (int, map[string]any, error) {
	status, body, err := s.call(ctx, req)
	if err != nil {
		return 0, nil, err
	}
	var out any
	if json.Unmarshal(body, &out) != nil {
		s.d.Log.Warn("第三方登入服務的回應不是 JSON", "host", req.URL.Host, "status", status)
		return 0, nil, errReply
	}
	fields, _ := out.(map[string]any)
	return status, fields, nil
}

func succeeded(status int) bool { return status >= 200 && status <= 299 }

func localPart(email string) string {
	name, _, _ := strings.Cut(email, "@")
	return name
}
