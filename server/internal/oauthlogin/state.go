package oauthlogin

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"net/http"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/login"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	stateTTL = 10 * time.Minute
	// 每種用途各自的上限。正常使用不會同時有這麼多筆。Node 沒有上限，這裡滿了會先移除最舊的。
	maxStates = 10_000

	googleCookie = "google_oauth_txn"
)

// state 是發起登入或綁定時記下的內容。binding 證明完成登入的和發起的是同一個瀏覽器或 App，
// 否則攻擊者可以把自己的授權結果交給受害者的瀏覽器，讓受害者登入攻擊者的帳號。
//
// userID 不是空白時只能用來綁定，而且要由同一個人的同一次登入送出。綁定用的 state 若能互換，
// 受害者會被誘導綁定攻擊者的 Google 帳號，攻擊者之後就能登入受害者的帳號。
//
// fresh 表示發出時已經確認過是本人，在 Google 的視窗停留超過五分鐘也能完成綁定。
type state struct {
	binding, userID, sessionID string
	fresh                      bool
	nonce, returnTo            string
	web, renew                 bool
}

// states 把登入用和綁定用的分開計算上限。登入用的不必登入就能索取，大量索取時只會擠掉登入用的，
// 不會讓正在綁定的人失敗。Passkey 的挑戰碼也是這樣做。
type states struct {
	login, link *httpapi.TTLMap[string, state]
}

func newStates(now func() time.Time) *states {
	return &states{httpapi.NewTTLMap[string, state](stateTTL, maxStates, now), httpapi.NewTTLMap[string, state](stateTTL, maxStates, now)}
}

// issue 對應 issueGoogleOAuthState，發出登入用的 state。
func (s *states) issue() (key string, entry state) { return s.add(state{}) }

func (s *states) add(entry state) (key string, added state) {
	key, entry.binding = base64.RawURLEncoding.EncodeToString(random()), hex.EncodeToString(random())
	if entry.userID == "" {
		s.login.Set(key, entry)
	} else {
		s.link.Set(key, entry)
	}
	return key, entry
}

// take 對應 consumeGoogleOAuthStateEntry。取出後立即作廢，後面的檢查不通過也不能再用一次。
// 用途由 boundTo 和 linksFor 檢查，拿到另一種用途的也一樣作廢。
func (s *states) take(v any) (state, bool) {
	key, _ := v.(string)
	if n := textx.Len(key); n < 20 || n > 200 {
		return state{}, false
	}
	if entry, ok := s.login.Take(key); ok {
		return entry, true
	}
	return s.link.Take(key)
}

// boundTo 只給登入使用，綁定用的 state 一律不通過。
func (s state) boundTo(token string) bool {
	return s.userID == "" && s.matchesBinding(token)
}

func (s state) matchesBinding(token string) bool {
	return s.binding != "" && subtle.ConstantTimeCompare([]byte(s.binding), []byte(token)) == 1
}

func (s state) linksFor(id auth.Identity) bool {
	return s.userID != "" && s.userID == id.ActorID && s.sessionID == id.SessionID
}

func random() []byte {
	b := make([]byte, 24)
	_, _ = rand.Read(b) // 標準庫保證不會回傳錯誤
	return b
}

// googleState 發出登入用的 state，加上 ?purpose=link 時發出綁定用的，要先登入，並回答要不要重新驗證身分。
//
// 同時用 Cookie 和 JSON 送出 binding。App 的連線和系統瀏覽器不共用 Cookie，只能從 JSON 讀。
func (s *Service) googleState(r *http.Request) (*httpapi.Response, error) {
	var link state
	var need login.Reauth
	if r.URL.Query().Get("purpose") == "link" {
		id, err := s.d.Auth.Authenticate(r)
		if err != nil {
			return nil, err
		}
		if need, err = login.From(s.d).AddMethodReauth(r.Context(), id); err != nil {
			return nil, err
		}
		link = state{userID: id.ActorID, sessionID: id.SessionID, fresh: need == login.ReauthNone}
	}
	key, entry := s.google.add(link)
	resp, err := httpapi.JSON(http.StatusOK, struct {
		State        string       `json:"state"`
		BindingToken string       `json:"bindingToken"`
		Reauth       login.Reauth `json:"reauth,omitzero"`
	}{key, entry.binding, need})
	if err != nil {
		return nil, err
	}
	resp.Header.Set("Cache-Control", "no-store")
	// nosemgrep: go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- Secure 依 NODE_ENV 決定，正式環境一定是 true
	resp.Cookies = append(resp.Cookies, &http.Cookie{
		Name: googleCookie, Value: entry.binding, Path: "/", HttpOnly: true, Secure: s.d.Env.Production(),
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
