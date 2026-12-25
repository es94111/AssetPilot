package obs

import (
	"log/slog"
	"math"
	"net/http"
	"net/url"
	"regexp"
	"strings"

	"github.com/getsentry/sentry-go"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// InitSentry 對應 sentry.server.config.ts，回傳是否已啟用。
//
// 沒有設定 SENTRY_DSN 時不建立任何連線，之後呼叫 sentry.CaptureException 也不會送出資料。
// DSN 格式錯誤只寫紀錄，不阻擋啟動。關機前由主程式呼叫 sentry.Flush 送完剩下的事件。
func InitSentry(env config.Env, log *slog.Logger) bool {
	options, ok := sentryOptions(env)
	if !ok {
		if textx.Trim(env.Get("SENTRY_DSN")) != "" {
			log.Error("Sentry 設定無效，已停用錯誤監控")
		}
		return false
	}
	if err := sentry.Init(options); err != nil {
		log.Error("Sentry 設定無效，已停用錯誤監控", "err", err)
		return false
	}
	return true
}

// Capture 把處理請求時非預期的錯誤送到 Sentry，對應 instrumentation.ts 的 onRequestError。
// 只附上方法與路徑，沒有啟用時不做任何事。
func Capture(r *http.Request, err error) { capture(sentry.CurrentHub(), r, err) }

func capture(hub *sentry.Hub, r *http.Request, err error) {
	hub.WithScope(func(scope *sentry.Scope) {
		scope.SetContext("request", sentry.Context{"method": r.Method, "path": RequestPath(r)})
		hub.CaptureException(err)
	})
}

// sentryOptions 在停用時回傳 false。不能把空的 DSN 交給 SDK，它會自己再讀一次環境變數。
func sentryOptions(env config.Env) (sentry.ClientOptions, bool) {
	dsn := SentryDSN(env)
	if dsn == "" {
		return sentry.ClientOptions{}, false
	}
	release := env.Get("SENTRY_RELEASE")
	if release == "" {
		release = env.Get("NEXT_PUBLIC_SENTRY_RELEASE")
	}
	rate := sampleRate(env)
	off := func() *sentry.KeyValueCollectionBehavior {
		return &sentry.KeyValueCollectionBehavior{Mode: sentry.CollectionOff}
	}
	return sentry.ClientOptions{
		Dsn:              dsn,
		Environment:      sentryEnvironment(env),
		Release:          release,
		EnableTracing:    rate > 0,
		TracesSampleRate: rate,
		// 對應 SENTRY_DATA_COLLECTION。沒有列出的項目 SDK 會預設收集，所以要逐一關閉。
		DataCollection: &sentry.DataCollection{
			UserInfo:    sentry.Set(false),
			Cookies:     off(),
			HTTPHeaders: &sentry.HeaderCollectionConfig{Request: off(), Response: off()},
			HTTPBodies:  []sentry.BodyType{},
			QueryParams: off(),
		},
		BeforeSend:            func(e *sentry.Event, _ *sentry.EventHint) *sentry.Event { return scrubEvent(e) },
		BeforeSendTransaction: func(e *sentry.Event, _ *sentry.EventHint) *sentry.Event { return scrubEvent(e) },
		BeforeBreadcrumb: func(b *sentry.Breadcrumb, _ *sentry.BreadcrumbHint) *sentry.Breadcrumb {
			return scrubBreadcrumb(b)
		},
	}, true
}

// SentryDSN 對應 getSentryDsn。移除舊格式 DSN 的密碼段，這個值也會送到瀏覽器。
func SentryDSN(env config.Env) string {
	dsn := textx.Trim(env.Get("SENTRY_DSN"))
	u, err := url.Parse(dsn)
	if err != nil || u.Scheme == "" || u.Host == "" {
		// 保留舊版的純文字設定錯誤。無法解析的網址可能仍帶有密碼，不能原樣公開。
		if strings.ContainsAny(dsn, ":@?#%= \t\r\n") {
			return ""
		}
		return dsn
	}
	// 帳密分隔符號落在其他欄位時，無法確認哪段可以公開。
	if (u.User == nil && strings.Contains(dsn, "@")) || strings.Contains(u.Path, "@") || strings.ContainsAny(u.User.Username(), ":@") {
		return ""
	}
	u.RawQuery, u.ForceQuery, u.Fragment = "", false, ""
	if name := u.User.Username(); name != "" {
		u.User = url.User(name)
	} else {
		u.User = nil
	}
	u.Host = strings.ToLower(u.Host)
	if port := u.Port(); (u.Scheme == "https" && port == "443") || (u.Scheme == "http" && port == "80") {
		u.Host = strings.TrimSuffix(u.Host, ":"+port)
	}
	if u.Path == "" {
		u.Path = "/"
	}
	return u.String()
}

// SentryBrowser 是 GET /api/sentry-config 的回應，沒有啟用時 DSN 為 null。
type SentryBrowser struct {
	DSN              *string `json:"dsn"`
	Environment      string  `json:"environment"`
	TracesSampleRate float64 `json:"tracesSampleRate"`
}

// SentryBrowserConfig 對應 getSentryBrowserConfig。
func SentryBrowserConfig(env config.Env) SentryBrowser {
	out := SentryBrowser{Environment: sentryEnvironment(env), TracesSampleRate: sampleRate(env)}
	if dsn := SentryDSN(env); dsn != "" {
		out.DSN = &dsn
	}
	return out
}

func sentryEnvironment(env config.Env) string {
	for _, name := range []string{"SENTRY_ENVIRONMENT", "NODE_ENV"} {
		if v := env.Get(name); v != "" {
			return v
		}
	}
	return "production"
}

// sampleRate 對應 parseSentryTracesSampleRate。沒有設定或無效時為 0.1，有效值限制在 0 到 1。
func sampleRate(env config.Env) float64 {
	const fallback = 0.1
	raw := env.Get("SENTRY_TRACES_SAMPLE_RATE")
	rate := jsin.Number(raw)
	if textx.Trim(raw) == "" || math.IsNaN(rate) || math.IsInf(rate, 0) {
		return fallback
	}
	return min(1, max(0, rate))
}

// StripURL 對應 stripUrlQueryAndFragment，移除查詢字串與 # 之後的內容。
func StripURL(s string) string {
	if i := strings.IndexAny(s, "?#"); i >= 0 {
		return s[:i]
	}
	return s
}

var (
	privateHeaders = map[string]bool{
		"referer": true, "forwarded": true, "x-forwarded-for": true, "x-real-ip": true, "cf-connecting-ip": true,
	}
	privateNames = map[string]bool{
		"http.query": true, "http.fragment": true, "url.query": true, "url.fragment": true,
		"query_string": true, "querystring": true,
	}
	// 畫面元素的描述可能帶有交易金額、分類或日期。
	elementName  = regexp.MustCompile(`target|selector|element|dom`)
	elementValue = regexp.MustCompile(`(?:aria-label|title)=`)
)

// scrubRecord 對應 sentryPrivacy.ts 的同名函式，直接修改傳入的 map。
func scrubRecord(record map[string]any) {
	for key, value := range record {
		lower := strings.ToLower(key)
		text, isText := value.(string)
		switch {
		case secretName.MatchString(key), privateHeaders[lower], privateNames[lower], strings.HasSuffix(lower, ".query_string"), strings.HasPrefix(lower, "user."),
			elementName.MatchString(lower), isText && elementValue.MatchString(text):
			delete(record, key)
		case isText && strings.Contains(lower, "url"):
			record[key] = Scrub(StripURL(text))
		case isText:
			record[key] = Scrub(text)
		}
	}
}

// scrubBreadcrumb 對應 scrubSentryBreadcrumb。回傳 nil 代表整筆丟棄。
func scrubBreadcrumb(b *sentry.Breadcrumb) *sentry.Breadcrumb {
	// 主控台紀錄可能有一次性初始化憑證，畫面操作可能有財務明細。
	if b == nil || b.Category == "console" || strings.HasPrefix(b.Category, "ui.") {
		return nil
	}
	b.Message = Scrub(b.Message)
	scrubRecord(b.Data)
	return b
}

// scrubDescription 對應 scrubSentrySpan 對 description 的處理。
func scrubDescription(description, op string) string {
	if elementValue.MatchString(description) {
		if op == "" {
			return "span"
		}
		return op
	}
	return Scrub(description)
}

// scrubSpan 對應 scrubSentrySpan。
func scrubSpan(s *sentry.Span) {
	s.Name = Scrub(StripURL(s.Name))
	s.Description = scrubDescription(s.Description, s.Op)
	scrubRecord(s.Data)
}

// scrubEvent 對應 scrubSentryEvent，另外遮蔽錯誤訊息裡的連線字串與權杖。
// Go 的錯誤訊息常帶有底層原因，只靠 Node 原本的規則不夠。
func scrubEvent(e *sentry.Event) *sentry.Event {
	e.User = sentry.User{}
	e.Message = Scrub(e.Message)
	e.Transaction = Scrub(StripURL(e.Transaction))
	for i := range e.Exception {
		e.Exception[i].Value = Scrub(e.Exception[i].Value)
	}
	if r := e.Request; r != nil {
		r.Cookies, r.Data, r.QueryString = "", "", ""
		r.Env = nil // SDK 會放入來源 IP
		r.URL = Scrub(StripURL(r.URL))
		for name := range r.Headers {
			if secretName.MatchString(name) || privateHeaders[strings.ToLower(name)] {
				delete(r.Headers, name)
			}
		}
	}
	kept := e.Breadcrumbs[:0]
	for _, b := range e.Breadcrumbs {
		if b = scrubBreadcrumb(b); b != nil {
			kept = append(kept, b)
		}
	}
	e.Breadcrumbs = kept
	// 整個交易本身的屬性放在 trace，不在 Spans 裡。
	if trace := e.Contexts["trace"]; trace != nil {
		if data, ok := trace["data"].(map[string]any); ok {
			scrubRecord(data)
		}
		if description, ok := trace["description"].(string); ok {
			op, _ := trace["op"].(string)
			trace["description"] = scrubDescription(description, op)
		}
	}
	for _, span := range e.Spans {
		scrubSpan(span)
	}
	return e
}
