package obs

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"errors"
	"log/slog"
	"net/http/httptest"
	"os"
	"reflect"
	"testing"

	"github.com/getsentry/sentry-go"

	"github.com/es94111/AssetPilot/server/internal/config"
)

const testDSN = "https://public:old-" + hush + "@sentry.invalid/1"

// fakeClient 用正式的設定，只把傳送端換成記憶體，不連外網。
func fakeClient(t *testing.T, env map[string]string) (*sentry.Hub, *sentry.MockTransport) {
	t.Helper()
	options, ok := sentryOptions(config.FromMap(env))
	if !ok {
		t.Fatal("有設定 DSN 應啟用")
	}
	transport := &sentry.MockTransport{}
	options.Transport = transport
	client, err := sentry.NewClient(options)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(client.Close)
	return sentry.NewHub(client, sentry.NewScope()), transport
}

func payload(t *testing.T, event *sentry.Event) string {
	t.Helper()
	b, err := json.Marshal(event)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// 沒有設定 DSN 時完全不送，也不可以讓 SDK 自己從執行環境讀到 DSN。
func TestSentryDisabledWithoutDSN(t *testing.T) {
	t.Setenv("SENTRY_DSN", testDSN)
	for _, dsn := range []string{"", "  "} {
		if InitSentry(config.FromMap(map[string]string{"SENTRY_DSN": dsn}), slog.New(slog.DiscardHandler)) {
			t.Errorf("SENTRY_DSN=%q 應停用", dsn)
		}
	}
	if client := sentry.CurrentHub().Client(); client.IsEnabled() {
		t.Error("不應建立 Sentry 連線")
	}
	if id := sentry.CaptureException(errors.New("x")); id != nil {
		t.Error("停用時不應產生事件")
	}
}

func TestSentryDSNHidesCredentials(t *testing.T) {
	for _, dsn := range []string{
		"https://public:" + hush + "%zz@sentry.invalid/1",
		"//public:" + hush + "@sentry.invalid/1",
		"https://public:42/" + hush + "@sentry.invalid/1",
		"https://public:42#" + hush + "@sentry.invalid/1",
		"https://public%3A" + hush + "@sentry.invalid/1",
		"token=" + hush,
	} {
		env := config.FromMap(map[string]string{"SENTRY_DSN": dsn})
		if SentryBrowserConfig(env).DSN != nil || SentryDSN(env) != "" {
			t.Fatal("無法安全分離帳密時，不應公開連線設定")
		}
		var out bytes.Buffer
		if InitSentry(env, NewLogger(config.FromMap(nil), &out)) || out.Len() == 0 {
			t.Error("應停用監控並通知管理員")
		}
		assertClean(t, "設定錯誤", out.String())
	}
	env := config.FromMap(map[string]string{"SENTRY_DSN": testDSN + "?token=" + hush + "#" + hush})
	if got := SentryBrowserConfig(env).DSN; got == nil || *got != "https://public@sentry.invalid/1" {
		t.Error("公開連線設定應保留主機、公開金鑰與專案路徑")
	}
}

func TestSentryInvalidDSNDoesNotStop(t *testing.T) {
	var out bytes.Buffer
	if InitSentry(config.FromMap(map[string]string{"SENTRY_DSN": "not-a-dsn"}), NewLogger(config.FromMap(nil), &out)) || out.Len() == 0 {
		t.Error("無效的 DSN 應停用並寫入紀錄")
	}
}

// 對應 dataCollection 完整關閉自動收集類別。
func TestSentryOptions(t *testing.T) {
	options, _ := sentryOptions(config.FromMap(map[string]string{
		"SENTRY_DSN": testDSN, "NODE_ENV": "production", "NEXT_PUBLIC_SENTRY_RELEASE": "v7", "SENTRY_TRACES_SAMPLE_RATE": "0",
	}))
	assertClean(t, "DSN", options.Dsn)
	if options.Environment != "production" || options.Release != "v7" || options.EnableTracing {
		t.Errorf("設定錯誤 %+v", options)
	}
	c := options.DataCollection
	for name, b := range map[string]*sentry.KeyValueCollectionBehavior{"cookies": c.Cookies, "request": c.HTTPHeaders.Request, "response": c.HTTPHeaders.Response, "query": c.QueryParams} {
		if b == nil || b.Mode != sentry.CollectionOff {
			t.Errorf("%s 應關閉收集", name)
		}
	}
	if c.HTTPBodies == nil || len(c.HTTPBodies) != 0 || c.UserInfo != sentry.Set(false) {
		t.Error("內文與使用者資料應關閉收集")
	}
	// SDK 日後新增收集項目時提醒重新評估，而不是沿用預設值。
	fields := 0
	for field := range reflect.TypeFor[sentry.DataCollection]().Fields() {
		if field.IsExported() {
			fields++
		}
	}
	if fields != 5 {
		t.Errorf("DataCollection 有 %d 個項目，請檢查是否要關閉新項目", fields)
	}
}

func TestSentryEventIsScrubbed(t *testing.T) {
	hub, transport := fakeClient(t, map[string]string{"SENTRY_DSN": testDSN, "SENTRY_ENVIRONMENT": "staging"})
	r := httptest.NewRequest("POST", "https://asset.example/transactions?token="+hush+"#"+hush, bytes.NewBufferString(hush))
	r.Header.Set("Authorization", "Bearer "+hush)
	r.Header.Set("Cookie", "authToken="+hush)
	r.RemoteAddr = "203.0.113.9:1234"
	scope := hub.Scope()
	scope.SetRequest(r)
	scope.SetUser(sentry.User{ID: hush, Email: hush + "@example.com", IPAddress: "203.0.113.9"})
	hub.AddBreadcrumb(&sentry.Breadcrumb{Category: "console", Message: "[setup] " + hush}, nil)
	hub.AddBreadcrumb(&sentry.Breadcrumb{Category: "http", Message: "password=" + hush, Data: map[string]any{"url": "/x?q=" + hush, "status_code": 500}}, nil)
	hub.CaptureException(errors.New("連線 postgres://user:" + hush + "@db/app 失敗"))
	events := transport.Events()
	if len(events) != 1 {
		t.Fatalf("應送出 1 個事件，得到 %d 個", len(events))
	}
	text := payload(t, events[0])
	assertClean(t, "事件", text)
	if bytes.Contains([]byte(text), []byte("203.0.113.9")) {
		t.Error("事件含有來源 IP")
	}
	e := events[0]
	if e.Environment != "staging" || len(e.Breadcrumbs) != 1 || e.Breadcrumbs[0].Data["url"] != "/x" || e.Exception[0].Value != "連線 "+redacted+" 失敗" {
		t.Errorf("一般內容應保留：%s", text)
	}
}

// 請求裡只有方法與路徑可以送出。
func TestCaptureLeavesOutRequestDetails(t *testing.T) {
	hub, transport := fakeClient(t, map[string]string{"SENTRY_DSN": testDSN})
	r := httptest.NewRequest("POST", "/api/accounts?token="+hush, bytes.NewBufferString(hush))
	r.Header.Set("Cookie", "authToken="+hush)
	capture(hub.Clone(), r, errors.New("查詢失敗 password="+hush))
	events := transport.Events()
	if len(events) != 1 {
		t.Fatalf("應送出 1 個事件，得到 %d 個", len(events))
	}
	assertClean(t, "事件", payload(t, events[0]))
	if got := events[0].Contexts["request"]; got["method"] != "POST" || got["path"] != "/api/accounts" || events[0].Request != nil {
		t.Errorf("得到 %v %v", got, events[0].Request)
	}
}

func TestSentryRequestPrivacy(t *testing.T) {
	hub, transport := fakeClient(t, map[string]string{"SENTRY_DSN": testDSN})
	r := httptest.NewRequest("GET", "/api/accounts%3Fsearch="+hush, nil)
	capture(hub, r, errors.New("查詢失敗"))
	events := transport.Events()
	if len(events) != 1 || events[0].Contexts["request"]["path"] != "/api/accounts" {
		t.Fatal("手動附上的請求路徑不應包含解碼後的查詢字串")
	}
	assertClean(t, "請求", payload(t, events[0]))

	event := &sentry.Event{
		Request: &sentry.Request{URL: "https://user:" + hush + "@asset.example/path", Headers: map[string]string{
			"X-Vault-Token": hush, "Proxy-Authorization": hush, "Referer": "https://asset.example/?q=" + hush, "Accept": "text/plain",
		}},
		Breadcrumbs: []*sentry.Breadcrumb{{Category: "http", Data: map[string]any{"client_secret": hush, "status_code": 403}}},
	}
	assertClean(t, "手動事件", payload(t, scrubEvent(event)))
	if event.Request.Headers["Accept"] != "text/plain" || event.Breadcrumbs[0].Data["status_code"] != 403 {
		t.Error("應保留非敏感標頭與狀態碼")
	}
}

func TestSentryTransactionIsScrubbed(t *testing.T) {
	hub, transport := fakeClient(t, map[string]string{"SENTRY_DSN": testDSN, "SENTRY_TRACES_SAMPLE_RATE": "1"})
	ctx := sentry.SetHubOnContext(context.Background(), hub)
	root := sentry.StartTransaction(ctx, "GET /api/transactions?q="+hush)
	root.SetData("http.query", hush)
	root.Description = "button[aria-label=" + hush + "]"
	child := root.StartChild("http.client")
	child.Description = `button[aria-label="` + hush + `"]`
	child.SetData("url.full", "https://asset.example/?q="+hush)
	child.Finish()
	root.Finish()
	events := transport.Events()
	if len(events) != 1 {
		t.Fatalf("應送出 1 個交易，得到 %d 個", len(events))
	}
	assertClean(t, "交易", payload(t, events[0]))
	if e := events[0]; e.Transaction != "GET /api/transactions" || e.Spans[0].Description != "http.client" || e.Spans[0].Data["url.full"] != "https://asset.example/" {
		t.Errorf("一般內容應保留：%s", payload(t, e))
	}
}

// 用 Node 的 scrubSentryEvent 與 scrubSentrySpan 逐筆核對遮蔽結果。
func TestSentryScrubMatchesNode(t *testing.T) {
	type breadcrumb struct {
		Category string         `json:"category"`
		Data     map[string]any `json:"data"`
	}
	type span struct {
		Name        string         `json:"name"`
		Op          string         `json:"op"`
		Description string         `json:"description"`
		Data        map[string]any `json:"data"`
	}
	type request struct {
		URL     string            `json:"url"`
		Headers map[string]string `json:"headers"`
	}
	raw, err := os.ReadFile("../../testdata/golden/sentry-scrub.json")
	if err != nil {
		t.Fatal(err)
	}
	var cases []struct {
		In struct {
			URL         string            `json:"url"`
			Headers     map[string]string `json:"headers"`
			Breadcrumbs []breadcrumb      `json:"breadcrumbs"`
			Span        span              `json:"span"`
		} `json:"in"`
		Out struct {
			User        any          `json:"user"`
			Request     request      `json:"request"`
			Breadcrumbs []breadcrumb `json:"breadcrumbs"`
			Span        span         `json:"span"`
		} `json:"out"`
	}
	// 多出未列的欄位代表 Node 多保留了內容，也要視為不同。
	if err := json.Unmarshal(raw, &cases, json.RejectUnknownMembers(true)); err != nil {
		t.Fatal(err)
	}
	if len(cases) != 2400 {
		t.Fatalf("sentry-scrub 有 %d 筆，應有 2400 筆", len(cases))
	}
	for i, c := range cases {
		event := &sentry.Event{
			User:    sentry.User{ID: "u1"},
			Request: &sentry.Request{URL: c.In.URL, Headers: c.In.Headers, Cookies: "a=b", Data: "x", QueryString: "q=1"},
		}
		for _, b := range c.In.Breadcrumbs {
			event.Breadcrumbs = append(event.Breadcrumbs, &sentry.Breadcrumb{Category: b.Category, Data: b.Data})
		}
		s := &sentry.Span{Name: c.In.Span.Name, Op: c.In.Span.Op, Description: c.In.Span.Description, Data: c.In.Span.Data}
		event.Spans = []*sentry.Span{s}
		scrubEvent(event)
		crumbs := []breadcrumb{}
		for _, b := range event.Breadcrumbs {
			crumbs = append(crumbs, breadcrumb{b.Category, b.Data})
		}
		r := event.Request
		if !event.User.IsEmpty() || r.Cookies != "" || r.Data != "" || r.QueryString != "" {
			t.Fatalf("第 %d 組沒有移除使用者或請求內容", i)
		}
		if !reflect.DeepEqual(request{r.URL, r.Headers}, c.Out.Request) {
			t.Fatalf("第 %d 組請求 %+v，應為 %+v", i, r, c.Out.Request)
		}
		if !reflect.DeepEqual(crumbs, c.Out.Breadcrumbs) {
			t.Fatalf("第 %d 組麵包屑 %+v，應為 %+v", i, crumbs, c.Out.Breadcrumbs)
		}
		if got := (span{s.Name, s.Op, s.Description, s.Data}); !reflect.DeepEqual(got, c.Out.Span) {
			t.Fatalf("第 %d 組區段 %+v，應為 %+v", i, got, c.Out.Span)
		}
	}
}
