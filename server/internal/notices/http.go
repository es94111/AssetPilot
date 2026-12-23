// Package notices 是 iPhone 通知記帳：把銀行與電子支付的消費通知交給辨識服務，回傳草稿。
//
// 對應 lib/notificationCaptureStore.ts、notificationRecognitionCore.ts、
// notificationRecognitionProvider.ts、notificationSources.ts 與三個 API 檔案。
// 只回傳草稿，不寫入交易。使用者確認之後才由一般的新增交易端點儲存。
package notices

import (
	"context"
	"errors"
	"net/http"
	"net/netip"
	"strconv"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

type service struct {
	d         *core.Deps
	resolve   resolver
	transport connector

	tests   *httpapi.Limiter // 管理員測試連線
	users   *httpapi.Limiter // 每個使用者的辨識次數
	overall *httpapi.Limiter // 全站合計，避免用光辨識服務的額度
}

func newService(d *core.Deps) *service {
	return &service{
		d: d, resolve: webhooks.ResolveTargetAddresses,
		transport: func(addr netip.Addr) http.RoundTripper { return webhooks.PinnedTransport(d, addr) },
		tests:     httpapi.NewLimiter(5, time.Minute),
		users:     httpapi.NewLimiter(12, time.Minute),
		overall:   httpapi.NewLimiter(120, time.Minute),
	}
}

// RegisterApp 登記 App 使用的擷取設定與辨識。
func RegisterApp(rt *httpapi.Router, d *core.Deps) { newService(d).registerApp(rt) }

// RegisterAdmin 登記後台的辨識服務設定。
func RegisterAdmin(rt *httpapi.Router, d *core.Deps) { newService(d).registerAdmin(rt) }

func (s *service) registerApp(rt *httpapi.Router) {
	const path = "/api/app/notification-capture"
	quiet := access.SkipAutomatic()
	rt.API("app", "GET "+path, s.d.Access.User(s.capture, quiet))
	rt.API("app", "PUT "+path, s.d.Access.User(s.enable, quiet))
	rt.API("app", "DELETE "+path, s.d.Access.User(s.disable, quiet))
	rt.API("app", "POST "+path+"/parse", s.parse)
}

func (s *service) registerAdmin(rt *httpapi.Router) {
	const path = "/api/admin/notification-ai"
	rt.API("admin", "GET "+path, s.d.Access.Admin(s.showSettings))
	rt.API("admin", "PUT "+path, s.d.Access.Admin(s.saveSettings))
	rt.API("admin", "POST "+path, s.d.Access.Admin(s.testConnection))
}

func (s *service) showSettings(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	c, err := s.load(r.Context())
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusOK, s.view(c))
}

func (s *service) saveSettings(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	body, err := jsin.ReadLimited(r, 4096)
	if err != nil {
		return nil, httpapi.Reject(sizeStatus(err), "設定內容格式或大小無效。")
	}
	// 內容可以慢慢送。真正寫入之前再確認一次管理員權限還在，和 Node 相同。
	id, err := s.d.Access.Auth.Authenticate(r)
	if err == nil {
		err = s.d.Access.Auth.CheckAdmin(r, id, false)
	}
	if err != nil {
		return nil, err
	}
	saved, err := s.save(r.Context(), body)
	if err != nil {
		return nil, err
	}
	view := s.view(saved)
	s.d.Audit.SensitiveAction(r, id, "admin.notification_ai.update", "success", map[string]bool{"enabled": view.Enabled})
	return apitoken.JSON(http.StatusOK, view)
}

func sizeStatus(err error) int {
	if errors.Is(err, jsin.ErrTooLarge) {
		return http.StatusRequestEntityTooLarge
	}
	return http.StatusBadRequest
}

// testMessages 是管理員測試連線失敗時的說明。
var testMessages = map[providerError]string{
	errAddress:     "API 主機須解析到公開位址。",
	errNetwork:     "連線逾時或無法連線，請檢查 API 網址。",
	errRedirect:    "API 服務回傳重新導向，請填入直接端點。",
	errCredentials: "API 服務拒絕授權，請檢查 Key。",
	errLimited:     "API 服務限制用量，請檢查配額或稍後再試。",
	errUpstream:    "API 服務拒絕請求，請檢查模型名稱及相容端點。",
	errResponse:    "API 服務回應無法識別，請確認模型能回傳 JSON。",
}

// category 取出失敗的類別，其他錯誤都當成無法識別的回應。
func category(err error) providerError {
	if known, ok := errors.AsType[providerError](err); ok {
		return known
	}
	return errResponse
}

func (s *service) testConnection(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	before, err := s.load(r.Context())
	if err != nil {
		return nil, err
	}
	p, ok := s.provider(before)
	if !ok {
		return nil, invalid("請先儲存有效的 API 設定。")
	}
	if !s.tests.Allow(id.OwnerID) {
		return nil, httpapi.Reject(http.StatusTooManyRequests, "測試連線過於頻繁，請稍後再試。")
	}
	n := Notice{
		SourceID: "ctbc", Title: "消費通知（設定測試）", Body: "您在測試商店刷卡消費 NT$75，授權成功。", ReceivedAt: usertime.ISO(s.d.Now()),
	}
	payload, sent, err := s.request(r.Context(), p, n, "Asia/Taipei", func() (bool, error) {
		now, err := s.load(r.Context())
		return now.version == before.version, err
	})
	if err == nil && !sent {
		return nil, httpapi.Reject(http.StatusConflict, "設定已變更，請重新測試。")
	}
	var got Recognition
	if err == nil {
		got, err = parseCompletion(payload, n, "Asia/Taipei")
	}
	if err == nil && (got.Draft == nil || got.Draft.Amount == nil || *got.Draft.Amount != "75" || got.Draft.Currency == nil || *got.Draft.Currency != "TWD") {
		err = errResponse
	}
	if err != nil {
		return nil, httpapi.Reject(http.StatusBadGateway, testMessages[category(err)])
	}
	return httpapi.JSON(http.StatusOK, map[string]bool{"success": true})
}

func (s *service) capture(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	c, err := s.load(r.Context())
	if err != nil {
		return nil, err
	}
	out := struct {
		Available bool     `json:"available"`
		Origin    string   `json:"origin"`
		Model     string   `json:"model"`
		Revision  string   `json:"revision"`
		Sources   []Source `json:"sources"`
	}{Sources: sources}
	if _, usable := s.provider(c); c.enabled && usable {
		out.Available, out.Model, out.Revision = true, c.model, c.revision
		out.Origin, _ = splitEndpoint(c.endpoint)
	}
	return apitoken.JSON(http.StatusOK, out)
}

func (s *service) enable(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, err := jsin.ReadLimited(r, 1024)
	if err != nil {
		return nil, httpapi.Reject(sizeStatus(err), "通知辨識設定格式錯誤。")
	}
	c, err := s.load(r.Context())
	if err != nil {
		return nil, err
	}
	if _, usable := s.provider(c); !c.enabled || !usable {
		return nil, coded(http.StatusServiceUnavailable, "provider_unavailable", "辨識服務尚未開放。")
	}
	fields, _ := body.(map[string]any)
	if c.revision == "" || fields["revision"] != any(c.revision) {
		return nil, coded(http.StatusConflict, "consent_required", "辨識服務已變更，請重新查看並同意。")
	}
	token, err := s.issue(r, id, c.revision)
	if err != nil {
		return nil, err
	}
	if token == "" {
		return nil, httpapi.Reject(http.StatusForbidden, "請從 iPhone App 重新登入後啟用。")
	}
	return apitoken.JSON(http.StatusOK, struct {
		Token    string `json:"token"`
		Revision string `json:"revision"`
	}{token, c.revision})
}

func coded(status int, code, message string) error {
	return httpapi.RejectBody(status, struct {
		Code  string `json:"code"`
		Error string `json:"error"`
	}{code, message})
}

func (s *service) disable(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if id.SessionID != "" {
		if err := s.revoke(r.Context(), id.SessionID); err != nil {
			return nil, err
		}
	}
	return apitoken.JSON(http.StatusOK, map[string]bool{"success": true})
}

// failed 是辨識端點的失敗回應，App 依 code 決定下一步，retryAfter 是 0 時不附標頭。
func failed(status int, code string, retryAfter int) (*httpapi.Response, error) {
	res, err := apitoken.JSON(status, map[string]string{"code": code})
	if err == nil && retryAfter > 0 {
		res.Header.Set("Retry-After", strconv.Itoa(retryAfter))
	}
	return res, err
}

// parse 只接受擷取專用的憑證，登入 Cookie 不能用，這個憑證也不能呼叫其他 API。
func (s *service) parse(r *http.Request) (*httpapi.Response, error) {
	if ready := s.d.Access.Ready; ready != nil {
		if err := ready(); err != nil {
			return nil, err
		}
	}
	ctx, header := r.Context(), httpapi.Header(r.Header, "Authorization")
	g, ok, err := s.authorize(ctx, header)
	if err != nil {
		return nil, err
	}
	if !ok {
		return failed(http.StatusUnauthorized, "capture_unauthorized", 0)
	}
	before, err := s.load(ctx)
	if err != nil {
		return nil, err
	}
	if g.revision != before.revision {
		return failed(http.StatusConflict, "consent_required", 0)
	}
	p, usable := s.provider(before)
	if !before.enabled || !usable {
		return failed(http.StatusServiceUnavailable, "provider_unavailable", 300)
	}
	body, err := jsin.ReadLimited(r, 8192)
	if err != nil {
		return failed(sizeStatus(err), "invalid_notice", 0)
	}
	status, n := prepare(body, s.d.Now())
	switch {
	case status == "invalid":
		return failed(http.StatusBadRequest, "invalid_notice", 0)
	case status == "ignored":
		return apitoken.JSON(http.StatusOK, Recognition{Outcome: "ignored"})
	case !s.users.Allow(g.userID) || !s.overall.Allow("all"):
		return failed(http.StatusTooManyRequests, "limited", 60)
	}

	started, gate := s.d.Now(), http.StatusOK
	payload, _, err := s.request(ctx, p, n, g.timezone, func() (bool, error) {
		var err error
		gate, err = s.recheck(ctx, header, before)
		return gate == http.StatusOK, err
	})
	switch gate {
	case http.StatusUnauthorized:
		return failed(gate, "capture_unauthorized", 0)
	case http.StatusConflict:
		return failed(gate, "consent_required", 0)
	case http.StatusServiceUnavailable:
		return failed(gate, "provider_unavailable", 60)
	}
	var out Recognition
	if err == nil {
		out, err = parseCompletion(payload, n, g.timezone)
	}
	elapsed := s.d.Now().Sub(started).Milliseconds()
	if err != nil {
		// 只記類別。錯誤內容可能帶有通知文字或服務的回應。
		s.d.Log.Warn("通知辨識失敗", "event", "notification_recognition", "errorType", string(category(err)), "durationMs", elapsed)
		if category(err) == errLimited {
			return failed(http.StatusTooManyRequests, "limited", 120)
		}
		return failed(http.StatusServiceUnavailable, "provider_unavailable", 60)
	}
	s.d.Log.Info("通知辨識完成", "event", "notification_recognition", "outcome", out.Outcome, "durationMs", elapsed)
	return apitoken.JSON(http.StatusOK, out)
}

// recheck 在送出之前再確認憑證、同意的版本與設定都沒有改變，回傳要用的狀態碼。
func (s *service) recheck(ctx context.Context, header string, before settings) (int, error) {
	g, ok, err := s.authorize(ctx, header)
	if err != nil {
		return http.StatusOK, err
	}
	now, err := s.load(ctx)
	switch {
	case err != nil:
		return http.StatusOK, err
	case !ok:
		return http.StatusUnauthorized, nil
	case g.revision != now.revision:
		return http.StatusConflict, nil
	case !now.enabled || now.version != before.version:
		return http.StatusServiceUnavailable, nil
	}
	return http.StatusOK, nil
}
