package oauthlogin

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"net/http"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	stateTTL = 10 * time.Minute
	// 正常使用不會同時有這麼多筆。Node 沒有上限，這裡滿了會先移除最舊的。
	maxStates = 10_000

	googleCookie = "google_oauth_txn"
	appleCookie  = "apple_oauth_txn"
)

// state 是發起登入時記下的內容。binding 證明完成登入的和發起的是同一個瀏覽器或 App，
// 否則攻擊者可以把自己的授權結果交給受害者的瀏覽器，讓受害者登入攻擊者的帳號。
type state struct {
	binding string
	nonce   string // 只有 Apple 使用，必須出現在身分令牌裡
	linkFor string // Apple 綁定流程發起人的 ID，登入流程是空字串
}

type states struct {
	m *httpapi.TTLMap[string, state]
}

func newStates(now func() time.Time) *states {
	return &states{httpapi.NewTTLMap[string, state](stateTTL, maxStates, now)}
}

// issue 對應 issueGoogleOAuthState 與 issueAppleOAuthState。
func (s *states) issue(linkFor string) (key string, entry state) {
	binding, nonce, id := random(), random(), random()
	key = base64.RawURLEncoding.EncodeToString(id)
	entry = state{hex.EncodeToString(binding), base64.RawURLEncoding.EncodeToString(nonce), linkFor}
	s.m.Set(key, entry)
	return key, entry
}

// take 對應 consumeGoogleOAuthStateEntry 與 consumeAppleOAuthStateEntry。取出後立即作廢，
// 後面的檢查不通過也不能再用一次。
func (s *states) take(v any) (state, bool) {
	key, _ := v.(string)
	if n := textx.Len(key); n < 20 || n > 200 {
		return state{}, false
	}
	return s.m.Take(key)
}

func (s state) boundTo(token string) bool {
	return s.binding != "" && subtle.ConstantTimeCompare([]byte(s.binding), []byte(token)) == 1
}

func random() []byte {
	b := make([]byte, 24)
	_, _ = rand.Read(b) // 標準庫保證不會回傳錯誤
	return b
}

func (s *Service) googleState(*http.Request) (*httpapi.Response, error) {
	key, entry := s.google.issue("")
	return s.stateResponse(googleCookie, entry.binding, struct {
		State        string `json:"state"`
		BindingToken string `json:"bindingToken"`
	}{key, entry.binding})
}

// appleState 只有 flow=link 要求登入，並把 state 綁定發起的人。
func (s *Service) appleState(r *http.Request) (*httpapi.Response, error) {
	linkFor := ""
	if r.URL.Query().Get("flow") == "link" {
		id, err := s.d.Access.Require(r)
		if err != nil {
			return nil, err
		}
		linkFor = id.ActorID
	}
	key, entry := s.apple.issue(linkFor)
	return s.stateResponse(appleCookie, entry.binding, struct {
		State        string `json:"state"`
		BindingToken string `json:"bindingToken"`
		Nonce        string `json:"nonce"`
	}{key, entry.binding, entry.nonce})
}

// stateResponse 同時用 Cookie 和 JSON 送出 binding。App 的連線和系統瀏覽器不共用 Cookie，只能從 JSON 讀。
func (s *Service) stateResponse(cookie, binding string, body any) (*httpapi.Response, error) {
	resp, err := httpapi.JSON(http.StatusOK, body)
	if err != nil {
		return nil, err
	}
	resp.Header.Set("Cache-Control", "no-store")
	// nosemgrep: go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- Secure 依 NODE_ENV 決定，正式環境一定是 true
	resp.Cookies = append(resp.Cookies, &http.Cookie{
		Name: cookie, Value: binding, Path: "/", HttpOnly: true, Secure: s.d.Env.Production(),
		SameSite: http.SameSiteLaxMode, MaxAge: int(stateTTL / time.Second), Expires: s.d.Now().Add(stateTTL),
	})
	return resp, nil
}

// turnstileToken 對應 String(body.turnstileToken || body["cf-turnstile-response"] || "")。
func turnstileToken(body jsin.Body) string {
	if v := body["turnstileToken"]; jsin.Truthy(v) {
		return jsin.String(v)
	}
	return jsin.String(body["cf-turnstile-response"])
}
