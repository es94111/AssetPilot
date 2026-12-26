package mailer

import (
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"mime"
	"mime/multipart"
	"mime/quotedprintable"
	"net/http"
	"net/mail"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

var hello = Message{To: "to@example.test", Subject: "帳本邀請：家用", HTML: `<p>您好</p><a href="https://example.test/?invite=1">接受</a>`}

func writePEM(t *testing.T, der []byte) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "ca.pem")
	if err := os.WriteFile(path, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestProviders(t *testing.T) {
	smtp := map[string]string{"SMTP_HOST": "mail"}
	resend := map[string]string{"RESEND_API_KEY": "k", "RESEND_FROM_EMAIL": "a@b.c"}
	for _, c := range []struct {
		primary, fallback string
		env               []map[string]string
		want              Providers
	}{
		{"", "", nil, Providers{}},
		{"smtp", "resend", nil, Providers{}},
		{"smtp", "resend", []map[string]string{smtp, resend}, Providers{"smtp", "resend"}},
		{"smtp", "smtp", []map[string]string{smtp}, Providers{"smtp", ""}},
		{"smtp", "resend", []map[string]string{resend}, Providers{"", "resend"}},
		{"resend", "smtp", []map[string]string{smtp}, Providers{"", "smtp"}},
		{"resend", "", []map[string]string{{"RESEND_API_KEY": "k"}}, Providers{}},
		{"SMTP", "ses", []map[string]string{smtp, resend}, Providers{}},
	} {
		env := map[string]string{"EMAIL_PROVIDER_PRIMARY": c.primary, "EMAIL_PROVIDER_FALLBACK": c.fallback}
		for _, more := range c.env {
			for k, v := range more {
				env[k] = v
			}
		}
		s := service(env)
		if got := s.ActiveProviders(); got != c.want || got.Any() != (c.want != Providers{}) {
			t.Errorf("%q %q %v：%+v", c.primary, c.fallback, c.env, got)
		}
	}
	if _, err := service(nil).SendStatsEmail(t.Context(), hello); !errors.Is(err, ErrNotConfigured) {
		t.Errorf("沒有設定時得到 %v", err)
	}
}

func TestSettings(t *testing.T) {
	for text, want := range map[string]int{"": 587, "0": 587, "abc": 587, " 25 ": 25, "2525x": 2525, "465.9": 465, "-1": -1} {
		if got := service(map[string]string{"SMTP_PORT": text}).smtp.port; got != want {
			t.Errorf("SMTP_PORT=%q：%d", text, got)
		}
	}
	for text, want := range map[string]bool{"": false, "1": true, "TRUE": true, "Yes": true, "on": false, " 1": false} {
		if got := service(map[string]string{"SMTP_SECURE": text}).smtp.secure; got != want {
			t.Errorf("SMTP_SECURE=%q：%v", text, got)
		}
	}
	for _, c := range [][3]string{
		{"", "a@b.c", "a@b.c"}, {"資產", "", ""}, {" 資產 ", "a@b.c", `"資產" <a@b.c>`},
		{"資產", "自訂 <a@b.c>", "自訂 <a@b.c>"}, {`a"b\c`, "a@b.c", `"a\"b\\c" <a@b.c>`},
	} {
		if got := service(map[string]string{"EMAIL_SENDER_NAME": c[0]}).FormatFromAddress(c[1]); got != c[2] {
			t.Errorf("%q %q：%q", c[0], c[1], got)
		}
	}
}

func TestSMTPDelivery(t *testing.T) {
	f := (&fakeSMTP{}).start(t)
	got, err := service(f.env("EMAIL_SENDER_NAME", "資產管家")).SendStatsEmail(t.Context(), hello)
	if err != nil {
		t.Fatal(err)
	}
	commands, mails := f.sent()
	if want := []string{"MAIL FROM:<from@example.test>", "RCPT TO:<to@example.test>", "DATA", "QUIT"}; !slices.Equal(commands[1:], want) {
		t.Errorf("指令 %q", commands)
	}
	header, subject, body := parsed(t, mails[0])
	from, err := header.AddressList("From")
	if err != nil || len(from) != 1 || from[0].Name != "資產管家" || from[0].Address != "from@example.test" {
		t.Errorf("寄件人 %v %v", from, err)
	}
	if subject != hello.Subject || body != hello.HTML || header.Get("To") != "<to@example.test>" ||
		header.Get("Content-Type") != "text/html; charset=UTF-8" || header.Get("Date") != "Wed, 23 Dec 2026 04:00:00 +0000" {
		t.Errorf("信件 %v\n%s", header, body)
	}
	if got.Provider != "smtp" || got.ID != header.Get("Message-ID") || !strings.HasSuffix(got.ID, "@example.test>") {
		t.Errorf("結果 %+v", got)
	}
}

// 名稱、主旨或收件人夾帶換行時，不能多出標頭、收件人或指令。
func TestSMTPHeaderInjection(t *testing.T) {
	f := (&fakeSMTP{}).start(t)
	s := service(f.env())
	m := hello
	m.Subject = "家用\r\nBcc: evil@example.test\n\n<b>假內容</b>\rX: 1"
	if _, err := s.SendStatsEmail(t.Context(), m); err != nil {
		t.Fatal(err)
	}
	_, mails := f.sent()
	header, subject, body := parsed(t, mails[0])
	if subject != "家用 Bcc: evil@example.test  <b>假內容</b> X: 1" || header.Get("Bcc") != "" || header.Get("X") != "" || body != hello.HTML {
		t.Errorf("主旨 %q，標頭 %v", subject, header)
	}
	before, _ := f.sent()
	m = hello
	m.To = "to@example.test>\r\nRCPT TO:<evil@example.test"
	if _, err := s.SendStatsEmail(t.Context(), m); err == nil {
		t.Error("收件人有換行時應該失敗")
	}
	after, _ := f.sent()
	if slices.ContainsFunc(after[len(before):], func(c string) bool { return strings.Contains(c, "RCPT") }) {
		t.Errorf("送出了 %q", after[len(before):])
	}
	if _, err := service(f.env("EMAIL_SENDER_NAME", "a\r\nBcc: evil@example.test\r\nb")).SendStatsEmail(t.Context(), hello); err == nil {
		_, mails := f.sent()
		if header, _, _ := parsed(t, mails[len(mails)-1]); header.Get("Bcc") != "" {
			t.Error("寄件人名稱多出標頭")
		}
	}
}

func TestSMTPRecipientIsOneAddress(t *testing.T) {
	f := (&fakeSMTP{}).start(t)
	for to, want := range map[string]string{
		"a..b@example.test": `RCPT TO:<"a..b"@example.test>`, "x,y@example.test": `RCPT TO:<"x,y"@example.test>`,
	} {
		before, _ := f.sent()
		if _, err := service(f.env()).SendStatsEmail(t.Context(), Message{To: to, Subject: "s", HTML: "h"}); err != nil {
			t.Errorf("%s：%v", to, err)
		}
		after, _ := f.sent()
		if got := slices.DeleteFunc(after[len(before):], func(c string) bool { return !strings.HasPrefix(c, "RCPT") }); !slices.Equal(got, []string{want}) {
			t.Errorf("%s：%q", to, got)
		}
	}
}

func TestSMTPLogin(t *testing.T) {
	plain := "AUTH PLAIN " + base64.StdEncoding.EncodeToString([]byte("\x00user\x00pass"))
	for _, c := range []struct {
		name, extension, password, want string
		fails                           bool
	}{
		{"優先用 PLAIN", "AUTH CRAM-MD5 LOGIN PLAIN", "pass", plain, false},
		{"只有 LOGIN", "AUTH LOGIN", "pass", "AUTH LOGIN", false},
		{"沒有認得的方式時試 PLAIN", "AUTH GSSAPI", "pass", plain, false},
		{"伺服器不支援登入就直接寄", "SIZE 100", "pass", "", false},
		{"沒有密碼", "AUTH PLAIN", "", "", true},
	} {
		f := (&fakeSMTP{extensions: []string{c.extension}}).start(t)
		_, err := service(f.env("SMTP_USER", "user", "SMTP_PASSWORD", c.password)).SendStatsEmail(t.Context(), hello)
		commands, mails := f.sent()
		auth := slices.DeleteFunc(commands, func(s string) bool { return !strings.HasPrefix(s, "AUTH") })
		if (err != nil) != c.fails || (len(mails) == 0) != c.fails || strings.Join(auth, "|") != c.want {
			t.Errorf("%s：%v %q", c.name, err, auth)
		}
	}
	f := (&fakeSMTP{extensions: []string{"AUTH PLAIN"}, replies: map[string]string{"AUTH": "535 bad password"}}).start(t)
	_, err := service(f.env("SMTP_USER", "user", "SMTP_PASSWORD", "secret-value")).SendStatsEmail(t.Context(), hello)
	if err == nil || !strings.Contains(err.Error(), "535") || strings.Contains(err.Error(), "secret-value") {
		t.Errorf("登入失敗得到 %v", err)
	}
}

func TestSMTPEncryption(t *testing.T) {
	config, ca := certificate(t)
	for _, implicit := range []bool{false, true} {
		secure := map[bool]string{true: "true", false: "false"}[implicit]
		f := (&fakeSMTP{tls: config, implicit: implicit, extensions: []string{"AUTH PLAIN"}}).start(t)
		if _, err := service(f.env("SMTP_SECURE", secure, "SMTP_USER", "user", "SMTP_PASSWORD", "pass")).SendStatsEmail(t.Context(), hello); err == nil {
			t.Error("不受信任的憑證應該拒絕")
		}
		commands, mails := f.sent()
		if len(mails) != 0 || slices.ContainsFunc(commands, func(c string) bool { return strings.HasPrefix(c, "AUTH") }) {
			t.Errorf("憑證沒通過卻送出 %q", commands)
		}
		if _, err := service(f.env("SMTP_SECURE", secure, "NODE_EXTRA_CA_CERTS", ca)).SendStatsEmail(t.Context(), hello); err != nil {
			t.Errorf("implicit=%v：%v", implicit, err)
		}
		if commands, mails := f.sent(); len(mails) != 1 || slices.Contains(commands, "STARTTLS") == implicit {
			t.Errorf("implicit=%v：%q", implicit, commands)
		}
	}
}

// 伺服器連上後不說話、中途不回應，都要在期限內失敗。
func TestSMTPTimeouts(t *testing.T) {
	if want := (smtpTimeouts{2 * time.Minute, 30 * time.Second, 10 * time.Minute}); service(nil).timeouts != want {
		t.Errorf("預設期限 %+v", service(nil).timeouts)
	}
	silent := (&fakeSMTP{silent: true}).start(t)
	stuck := (&fakeSMTP{replies: map[string]string{"MAIL": "250-still going"}}).start(t)
	for name, c := range map[string]struct {
		f *fakeSMTP
		t smtpTimeouts
	}{
		"沒有招呼語": {silent, smtpTimeouts{time.Minute, 50 * time.Millisecond, time.Minute}},
		"中途停住":  {stuck, smtpTimeouts{time.Minute, time.Minute, 100 * time.Millisecond}},
	} {
		s := service(c.f.env())
		s.timeouts = c.t
		start := time.Now()
		_, err := s.SendStatsEmail(t.Context(), hello)
		if err == nil || !strings.Contains(err.Error(), "郵件伺服器沒有回應") || time.Since(start) > 5*time.Second {
			t.Errorf("%s：%v，花了 %v", name, err, time.Since(start))
		}
	}
}

func TestResend(t *testing.T) {
	base, requests, bodies := fakeResend(t, http.StatusOK, `{"id":"mail-1"}`)
	env := map[string]string{
		"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "key", "RESEND_FROM_EMAIL": "from@example.test",
		"EMAIL_SENDER_NAME": "資產", "RESEND_BASE_URL": base, "NODE_ENV": "test",
	}
	got, err := service(env).SendStatsEmail(t.Context(), hello)
	if err != nil || got != (Delivery{"resend", "mail-1"}) {
		t.Fatalf("%+v %v", got, err)
	}
	r := (*requests)[0]
	if r.Method != http.MethodPost || r.URL.Path != "/emails" || r.Header.Get("Authorization") != "Bearer key" || r.Header.Get("Content-Type") != "application/json" {
		t.Errorf("請求 %s %s %v", r.Method, r.URL, r.Header)
	}
	var body map[string]any
	if err := json.Unmarshal([]byte((*bodies)[0]), &body); err != nil {
		t.Fatal(err)
	}
	if len(body) != 4 || body["from"] != `"資產" <from@example.test>` || body["subject"] != hello.Subject || body["html"] != hello.HTML ||
		!slices.Equal(body["to"].([]any), []any{"to@example.test"}) {
		t.Errorf("內容 %v", body)
	}
	for _, c := range []struct {
		status      int
		reply, want string
	}{
		{403, `{"statusCode":403,"message":"網域未驗證"}`, "網域未驗證"},
		{403, `{"message":"invalid authorization: Bearer key"}`, "Resend 寄送失敗"},
		{429, `{"message":"Too many requests"}`, "Too many requests"},
		{422, `{}`, "Resend 寄送失敗"},
		{502, `<html>`, "Internal server error. We are unable to process your request right now, please try again later."},
		{200, `<html>`, "Unable to fetch data. The request could not be resolved."},
	} {
		env["RESEND_BASE_URL"], _, _ = fakeResend(t, c.status, c.reply)
		if _, err := service(env).SendStatsEmail(t.Context(), hello); err == nil || err.Error() != c.want {
			t.Errorf("%d：%v", c.status, err)
		}
	}
	env["RESEND_BASE_URL"] = "http://127.0.0.1:1"
	if _, err := service(env).SendStatsEmail(t.Context(), hello); err == nil || err.Error() != "Unable to fetch data. The request could not be resolved." {
		t.Errorf("連不上：%v", err)
	}
}

type resendTransport func(*http.Request) (*http.Response, error)

func (f resendTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestResendDestination(t *testing.T) {
	for _, c := range []struct {
		base, mode string
		status     int
		wantCalls  int
	}{
		{"http://mail.example.test", "test", 0, 0},
		{"http://127.0.0.1", "production", 0, 0},
		{"https://user@mail.example.test", "production", 0, 0},
		{"https://mail.example.test?key=private", "production", 0, 0},
		{"https://mail.example.test#fragment", "production", 0, 0},
		{"https://mail.example.test/api", "production", 302, 1},
		{"https://mail.example.test/api", "production", 307, 1},
		{"https://mail.example.test/api", "production", 308, 1},
	} {
		s := service(map[string]string{
			"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "test-key", "RESEND_FROM_EMAIL": "from@example.test",
			"RESEND_BASE_URL": c.base, "NODE_ENV": c.mode,
		})
		calls := 0
		s.d.HTTP.Transport = resendTransport(func(r *http.Request) (*http.Response, error) {
			calls++
			if r.Body != nil {
				_ = r.Body.Close()
			}
			if calls > 1 || r.URL.String() != "https://mail.example.test/api/emails" {
				t.Error("寄信請求送往未核准的網址")
				return &http.Response{StatusCode: 204, Body: http.NoBody}, nil
			}
			return &http.Response{StatusCode: c.status, Header: http.Header{"Location": {"https://other.example.test/"}}, Body: http.NoBody}, nil
		})
		_, err := s.SendStatsEmail(t.Context(), hello)
		if err == nil || calls != c.wantCalls || s.d.HTTP.CheckRedirect != nil {
			t.Errorf("%s 請求 %d 次，錯誤 %v", c.base, calls, err)
		}
	}
}

func TestFallback(t *testing.T) {
	refused := (&fakeSMTP{replies: map[string]string{"RCPT": "550 no such user"}}).start(t)
	base, requests, _ := fakeResend(t, http.StatusOK, `{"id":"r"}`)
	both := []string{"NODE_ENV", "test", "EMAIL_PROVIDER_FALLBACK", "resend", "RESEND_API_KEY", "k", "RESEND_FROM_EMAIL", "a@b.c", "RESEND_BASE_URL"}
	if got, err := service(refused.env(append(both, base)...)).SendStatsEmail(t.Context(), hello); err != nil || got.Provider != "resend" {
		t.Errorf("主要通道失敗：%+v %v", got, err)
	}
	if _, err := service(refused.env()).SendStatsEmail(t.Context(), hello); err == nil || !strings.Contains(err.Error(), "550") {
		t.Errorf("沒有備援：%v", err)
	}
	broken, _, _ := fakeResend(t, http.StatusForbidden, `{"message":"備援也失敗"}`)
	if _, err := service(refused.env(append(both, broken)...)).SendStatsEmail(t.Context(), hello); err == nil || err.Error() != "備援也失敗" {
		t.Errorf("都失敗：%v", err)
	}

	// 主要通道收下信件後才斷線，不能再用備援寄第二封。
	dropped := (&fakeSMTP{dropAfter: true}).start(t)
	before := len(*requests)
	got, err := service(dropped.env(append(both, base)...)).SendStatsEmail(t.Context(), hello)
	if _, mails := dropped.sent(); err != nil || got.Provider != "smtp" || len(mails) != 1 || len(*requests) != before {
		t.Errorf("收下後斷線：%+v %v，備援寄了 %d 封", got, err, len(*requests)-before)
	}
}

// 有純文字版與圖片時，信箱要能選擇看得懂的版本，圖片要和 HTML 放在一起，不會變成附件。
var letter = Message{To: "to@example.test", Subject: "收支\r\n報表", HTML: `<img src="cid:sky@example">`, Text: "純文字", Images: []Image{{ID: "sky@example", Name: "sky.png", PNG: []byte("\x89PNG 圖")}}}

func TestSMTPRichMessage(t *testing.T) {
	f := (&fakeSMTP{}).start(t)
	if _, err := service(f.env()).SendStatsEmail(t.Context(), letter); err != nil {
		t.Fatal(err)
	}
	_, mails := f.sent()
	m, err := mail.ReadMessage(strings.NewReader(mails[0]))
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	var walk func(kind string, header func(string) string, body io.Reader)
	walk = func(kind string, header func(string) string, body io.Reader) {
		media, params, err := mime.ParseMediaType(kind)
		if err != nil {
			t.Fatal(err)
		}
		if strings.HasPrefix(media, "multipart/") {
			got = append(got, media)
			for parts := multipart.NewReader(body, params["boundary"]); ; {
				p, err := parts.NextRawPart()
				if errors.Is(err, io.EOF) {
					return
				}
				if err != nil {
					t.Fatal(err)
				}
				walk(p.Header.Get("Content-Type"), p.Header.Get, p)
			}
		}
		switch header("Content-Transfer-Encoding") {
		case "quoted-printable":
			body = quotedprintable.NewReader(body)
		case "base64":
			body = base64.NewDecoder(base64.StdEncoding, body)
		}
		b, err := io.ReadAll(body)
		if err != nil {
			t.Fatal(err)
		}
		disposition, _, _ := strings.Cut(header("Content-Disposition"), ";")
		got = append(got, strings.TrimSpace(media+" "+string(b)+" "+disposition+" "+header("Content-ID")))
	}
	walk(m.Header.Get("Content-Type"), m.Header.Get, m.Body)
	want := []string{"multipart/related", "multipart/alternative", "text/plain " + letter.Text, "text/html " + letter.HTML, "image/png \x89PNG 圖 inline <sky@example>"}
	if !slices.Equal(got, want) {
		t.Errorf("信件的結構是 %q\n應為 %q", got, want)
	}
}

func TestResendRichMessage(t *testing.T) {
	base, _, bodies := fakeResend(t, http.StatusOK, `{"id":"mail-1"}`)
	env := map[string]string{"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "key", "RESEND_FROM_EMAIL": "from@example.test", "RESEND_BASE_URL": base, "NODE_ENV": "test"}
	if _, err := service(env).SendStatsEmail(t.Context(), letter); err != nil {
		t.Fatal(err)
	}
	var body struct {
		Subject     string           `json:"subject"`
		Text        string           `json:"text"`
		Attachments []map[string]any `json:"attachments"`
	}
	if err := json.Unmarshal([]byte((*bodies)[0]), &body); err != nil {
		t.Fatal(err)
	}
	if body.Subject != "收支 報表" || body.Text != letter.Text || len(body.Attachments) != 1 || body.Attachments[0]["content_id"] != "sky@example" ||
		body.Attachments[0]["content_type"] != "image/png" || body.Attachments[0]["filename"] != "sky.png" {
		t.Errorf("內容 %s", (*bodies)[0])
	}
}
