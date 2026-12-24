package mcpauth

import (
	"errors"
	"net/http"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// AuthorizePage 是授權頁要顯示的內容。Message 不是空字串時只顯示錯誤，其餘欄位用不到。
type AuthorizePage struct {
	Message  string
	LoginURL string // 重新登入後會回到這次授權

	ClientName, UserName, Scope string
	RedirectHost                string // 同意後會回到哪個網站
	ClientHost                  string // 用網址自我描述的 AI 工具才有
	Loopback                    bool   // 會回到這台電腦上的程式
	Fields                      []Field
}

// Field 是表單的隱藏欄位，按下按鈕後送到 POST /api/oauth/authorize。
type Field struct{ Name, Value string }

// AuthorizePage 對應 app/oauth/authorize/page.tsx，檢查順序相同。
// signIn 要求登入，參數是登入後要回到的位置。
//
// 找不到 AI 工具或返回網址沒有註冊時就地顯示錯誤，絕不轉址。
// 之後的錯誤才帶著 error 轉回 AI 工具，以 httpapi.RejectError 回傳。
func (s *Service) AuthorizePage(r *http.Request, signIn func(returnTo string) (auth.PageUser, error)) (*AuthorizePage, error) {
	query, returnTo := readAuthorizeQuery(r.URL.RawQuery)
	refuse := func(message string) (*AuthorizePage, error) {
		return &AuthorizePage{Message: message, LoginURL: "/login?returnTo=" + componentEscape(returnTo)}, nil
	}
	clientID := query.get("client_id")
	if clientID == "" {
		return refuse("授權請求缺少 client_id。")
	}
	user, err := signIn(returnTo)
	if err != nil {
		return nil, err
	}
	client, err := s.Client(r.Context(), clientID)
	if err != nil {
		oauthHandlers{s.d, s}.report(r, err)
		if known, ok := errors.AsType[*Error](err); ok {
			return refuse(known.Message)
		}
		return refuse("無法讀取 MCP client 資訊。")
	}
	if client == nil {
		return refuse("找不到這個 MCP client，請回到 AI 工具重新連線。")
	}
	redirectURI := query.get("redirect_uri")
	if !client.AllowsRedirect(redirectURI) {
		return refuse("MCP client 的返回網址未註冊。")
	}
	urls, err := s.URLs(r)
	var approved *Authorization
	if err == nil {
		approved, err = client.Authorize(AuthorizationRequest{
			ResponseType: query.get("response_type"), RedirectURI: redirectURI, Challenge: query.get("code_challenge"),
			ChallengeMode: query.get("code_challenge_method"), Scope: query.get("scope"), Resource: query.get("resource"),
		}, urls.Resource)
	}
	if err != nil {
		oauthHandlers{s.d, s}.report(r, err)
		target, failed := RedirectURL(redirectURI, ErrorResult(err, query.get("state"), ""))
		if failed != nil {
			return nil, failed
		}
		return nil, &httpapi.RejectError{Response: &httpapi.Response{
			Status: http.StatusTemporaryRedirect, Header: http.Header{"Location": {target}},
		}}
	}
	target, ok := parseURL(approved.RedirectURI)
	if !ok {
		return nil, errors.New("返回網址無法解析")
	}
	page := &AuthorizePage{
		ClientName: client.Name, UserName: user.DisplayName, Scope: OAuthScope,
		RedirectHost: target.hostPort(), Loopback: slices.Contains(loopbackHosts, target.host),
		Fields: []Field{
			{"client_id", client.ID}, {"response_type", "code"}, {"redirect_uri", approved.RedirectURI},
			{"code_challenge", approved.Challenge}, {"code_challenge_method", "S256"},
			{"scope", strings.Join(approved.Scopes, " ")}, {"resource", approved.Resource}, {"state", query.get("state")},
		},
	}
	if u, ok := parseURL(client.ID); ok && strings.HasPrefix(client.ID, "https://") {
		page.ClientHost = u.hostPort()
	}
	return page, nil
}

// readAuthorizeQuery 讀取網址參數，同名的取第一個。returnTo 對應 buildReturnTo，不含空白的參數。
func readAuthorizeQuery(raw string) (query formBody, returnTo string) {
	query = formBody{}
	params := parseForm(raw)
	for _, p := range params {
		query[p.name] = append(query[p.name], p.value)
	}
	var pairs []string
	for i, p := range params {
		first := !slices.ContainsFunc(params[:i], func(earlier param) bool { return earlier.name == p.name })
		if first && p.value != "" {
			pairs = append(pairs, formEscape(p.name)+"="+formEscape(p.value))
		}
	}
	return query, "/oauth/authorize?" + strings.Join(pairs, "&")
}

// componentEscape 對應 encodeURIComponent。
func componentEscape(s string) string {
	return strings.NewReplacer("+", "%20", "%7E", "~", "%21", "!", "%27", "'", "%28", "(", "%29", ")", "%2A", "*").Replace(formEscape(s))
}
