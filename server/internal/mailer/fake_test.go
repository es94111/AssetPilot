package mailer

import (
	"bufio"
	"crypto/tls"
	"encoding/base64"
	"io"
	"mime"
	"mime/quotedprintable"
	"net"
	"net/http"
	"net/http/httptest"
	"net/mail"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
)

// fakeSMTP 是只在本機監聽的郵件伺服器，記下收到的指令和信件，不會轉寄。
type fakeSMTP struct {
	extensions []string          // EHLO 的回應
	replies    map[string]string // 指令開頭對應的回應，沒列的都接受
	tls        *tls.Config       // 有值就支援 STARTTLS，implicit 時一連線就加密
	implicit   bool
	silent     bool // 連上後不說話
	dropAfter  bool // 收下信件後直接斷線，不理會 QUIT

	mu       sync.Mutex
	commands []string
	mails    []string
	port     int
}

func (f *fakeSMTP) start(t *testing.T) *fakeSMTP {
	t.Helper()
	l, err := (&net.ListenConfig{}).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	f.port = l.Addr().(*net.TCPAddr).Port
	var wg sync.WaitGroup
	wg.Go(func() {
		for {
			conn, err := l.Accept()
			if err != nil {
				return
			}
			wg.Go(func() { f.serve(conn) })
		}
	})
	t.Cleanup(func() { _ = l.Close(); wg.Wait() })
	return f
}

func (f *fakeSMTP) record(command string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.commands = append(f.commands, command)
}

func (f *fakeSMTP) serve(conn net.Conn) {
	defer func() { _ = conn.Close() }()
	_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
	if f.implicit {
		conn = tls.Server(conn, f.tls)
	}
	in := bufio.NewReader(conn)
	if f.silent {
		_, _ = io.Copy(io.Discard, in)
		return
	}
	say := func(line string) { _, _ = io.WriteString(conn, line+"\r\n") }
	say("220 fake ESMTP")
	encrypted := f.implicit
	for {
		line, err := in.ReadString('\n')
		if err != nil {
			return
		}
		line = strings.TrimRight(line, "\r\n")
		f.record(line)
		custom := ""
		for prefix, reply := range f.replies {
			if strings.HasPrefix(line, prefix) {
				custom = reply
			}
		}
		switch {
		case custom != "":
			say(custom)
		case strings.HasPrefix(line, "EHLO"):
			lines := append([]string{"fake"}, f.extensions...)
			if f.tls != nil && !encrypted {
				lines = append(lines, "STARTTLS")
			}
			for i, l := range lines {
				say("250" + map[bool]string{true: " ", false: "-"}[i == len(lines)-1] + l)
			}
		case line == "STARTTLS":
			say("220 go")
			conn = tls.Server(conn, f.tls)
			in, encrypted = bufio.NewReader(conn), true
		case strings.HasPrefix(line, "AUTH PLAIN"):
			say("235 ok")
		case strings.HasPrefix(line, "AUTH LOGIN"):
			for _, prompt := range []string{"Username:", "Password:"} {
				say("334 " + base64.StdEncoding.EncodeToString([]byte(prompt)))
				answer, _ := in.ReadString('\n')
				f.record(strings.TrimSpace(answer))
			}
			say("235 ok")
		case line == "DATA":
			say("354 go")
			var b strings.Builder
			for {
				l, err := in.ReadString('\n')
				if err != nil {
					return
				}
				if l == ".\r\n" {
					break
				}
				b.WriteString(strings.TrimPrefix(l, "."))
			}
			f.mu.Lock()
			f.mails = append(f.mails, b.String())
			f.mu.Unlock()
			say("250 queued")
			if f.dropAfter {
				return
			}
		case line == "QUIT":
			say("221 bye")
			return
		case strings.HasPrefix(line, "MAIL FROM:"), strings.HasPrefix(line, "RCPT TO:"):
			say("250 ok")
		default:
			say("550 unexpected") // 多送 NOOP 或 RSET 會在這裡失敗
		}
	}
}

func (f *fakeSMTP) sent() (commands, mails []string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return slices.Clone(f.commands), slices.Clone(f.mails)
}

func (f *fakeSMTP) env(extra ...string) map[string]string {
	out := map[string]string{
		"NODE_ENV": "test", "EMAIL_PROVIDER_PRIMARY": "smtp", "SMTP_HOST": "127.0.0.1", "SMTP_PORT": strconv.Itoa(f.port), "SMTP_FROM": "from@example.test",
	}
	for i := 0; i < len(extra); i += 2 {
		out[extra[i]] = extra[i+1]
	}
	return out
}

func service(env map[string]string) *Service {
	return New(&core.Deps{
		Env: config.FromMap(env), HTTP: &http.Client{Timeout: 5 * time.Second},
		Now: func() time.Time { return time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC) },
	})
}

// parsed 解開一封收到的信，確認收件人的郵件軟體看到的內容。
func parsed(t *testing.T, raw string) (header mail.Header, subject, body string) {
	t.Helper()
	m, err := mail.ReadMessage(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	if subject, err = new(mime.WordDecoder).DecodeHeader(m.Header.Get("Subject")); err != nil {
		t.Fatal(err)
	}
	if got := m.Header.Get("Content-Transfer-Encoding"); got != "quoted-printable" {
		t.Fatalf("編碼是 %q", got)
	}
	b, err := io.ReadAll(quotedprintable.NewReader(m.Body))
	if err != nil {
		t.Fatal(err)
	}
	return m.Header, subject, strings.TrimSpace(string(b))
}

// fakeResend 回傳固定內容，並記下收到的請求。
func fakeResend(t *testing.T, status int, reply string) (base string, requests *[]*http.Request, bodies *[]string) {
	t.Helper()
	requests, bodies = &[]*http.Request{}, &[]string{}
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		*requests, *bodies = append(*requests, r), append(*bodies, string(b))
		w.WriteHeader(status)
		_, _ = io.WriteString(w, reply)
	}))
	t.Cleanup(server.Close)
	return server.URL, requests, bodies
}

// certificate 是 httptest 內建的憑證，適用 127.0.0.1 與 example.com。
func certificate(t *testing.T) (server *tls.Config, pemFile string) {
	t.Helper()
	s := httptest.NewTLSServer(nil)
	defer s.Close()
	return &tls.Config{Certificates: s.TLS.Certificates, MinVersion: tls.VersionTLS12}, writePEM(t, s.Certificate().Raw)
}
