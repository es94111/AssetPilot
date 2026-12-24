package main

import (
	"bytes"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"image"
	"image/png"
	"io"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"regexp"
	"strings"
	"time"
)

// origin 是瀏覽器看到的網址，請求實際送到容器的 IP。
const origin, siteHost = "http://localhost:3000", "localhost"

type fields = map[string]any

// app 是一個執行中的 AssetPilot，v6 與 v7 的用法相同。
type app struct {
	*container
	db     *database
	cookie string
	header http.Header // 每個請求都附上的標頭
	base   string      // 請求送到哪裡，空字串代表容器的 3000 埠
}

// startApp 啟動映像。extra 是額外的 docker run 參數。
func (l *lab) startApp(name, image string, db *database, extra ...string) *app {
	args := []string{
		"--env", "DATABASE_URL=" + db.url("assetpilot"), "--env", "ALLOWED_ORIGINS=" + origin,
	}
	if image == l.image {
		args = append(args, "--platform", l.platform)
	}
	return &app{container: l.run(name, image, append(args, extra...)), db: db}
}

func (a *app) request(method, path, contentType string, body io.Reader) (*http.Request, error) {
	base := a.base
	if base == "" {
		base = "http://" + a.ip + ":3000"
	}
	r, err := http.NewRequestWithContext(a.l.ctx, method, base+path, body)
	if err != nil {
		return nil, err
	}
	for name, values := range a.header {
		r.Header[name] = values
	}
	r.Host = "localhost:3000"
	r.Header.Set("Origin", origin)
	r.Header.Set("Content-Type", contentType)
	if a.cookie != "" {
		r.Header.Set("Cookie", a.cookie)
	}
	return r, nil
}

var client = &http.Client{
	Timeout:       5 * time.Minute,
	Transport:     &http.Transport{DisableKeepAlives: true},
	CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
}

func (a *app) send(method, path, contentType string, body io.Reader) (status int, content []byte, header http.Header, err error) {
	r, err := a.request(method, path, contentType, body)
	if err != nil {
		return 0, nil, nil, err
	}
	resp, err := client.Do(r)
	if err != nil {
		return 0, nil, nil, err
	}
	defer func() { _ = resp.Body.Close() }()
	content, err = io.ReadAll(resp.Body)
	return resp.StatusCode, content, resp.Header, err
}

// status 只回傳狀態碼，連不上時是 0。
func (a *app) status(path string) int {
	status, _, _, _ := a.send("GET", path, "application/json", nil)
	return status
}

// api 送出 JSON 並解開回應。狀態碼不是 want 就失敗。
func (a *app) api(method, path string, want int, body any) fields {
	b, err := json.Marshal(body)
	a.l.must(err, "產生請求")
	status, content, header, err := a.send(method, path, "application/json", bytes.NewReader(b))
	a.l.must(err, method+" "+path)
	shown := content
	if a.l.private {
		shown = nil
	}
	a.l.check(status == want, "%s %s 得到 %d %.300s，應為 %d", method, path, status, shown, want)
	for _, line := range header.Values("Set-Cookie") {
		if c, err := http.ParseSetCookie(line); err == nil && c.Name == "authToken" && c.Value != "" {
			a.cookie = c.Name + "=" + c.Value
		}
	}
	out := fields{}
	if len(content) > 0 && content[0] == '{' {
		a.l.must(json.Unmarshal(content, &out), "解析 "+path)
	}
	return out
}

func (a *app) waitHealthy(limit time.Duration) time.Duration {
	start := time.Now()
	a.l.eventually(limit, a.name+" 的 /api/health", func() bool {
		a.l.check(a.running(), "容器自己停止了")
		return a.status("/api/health") == http.StatusOK
	})
	return time.Since(start)
}

// waitReady 等到需要登入的功能也能使用，a.cookie 要有有效的登入。
func (a *app) waitReady(limit time.Duration) {
	a.waitHealthy(limit)
	a.l.eventually(limit, a.name+" 可以使用", func() bool {
		a.l.check(a.running(), "容器自己停止了")
		return a.status("/api/accounts") == http.StatusOK
	})
}

var printedToken = regexp.MustCompile(`\[setup\] token: (\S+)`)

// setup 用紀錄裡的一次性憑證完成首次設定。
func (a *app) setup() *passkey {
	a.waitHealthy(2 * time.Minute)
	var token string
	a.l.eventually(time.Minute, "印出首次設定憑證", func() bool {
		if m := printedToken.FindStringSubmatch(a.logs()); m != nil {
			token = m[1]
		}
		return token != ""
	})
	status := a.api("GET", "/api/setup/status", 200, nil)
	a.l.check(status["required"] == true, "首次設定的狀態是 %v", status)
	key := newPasskey()
	who := fields{"token": token, "email": "smoke@example.com", "displayName": "容器測試"}
	issued := a.api("POST", "/api/setup/passkey/challenge", 200, who)
	who["challengeKey"], who["deviceName"] = issued["key"], "容器測試"
	who["registration"] = key.registration(issued["challenge"].(string))
	a.api("POST", "/api/setup/passkey/register", 200, who)
	a.api("POST", "/api/setup/passkey/challenge", 404, who) // 只能用一次
	return key
}

func (a *app) login(key *passkey) {
	a.cookie = ""
	a.l.check(a.status("/api/accounts") == 401, "沒有登入時應該回 401")
	issued := a.api("GET", "/api/auth/passkey/challenge", 200, nil)
	a.api("POST", "/api/auth/passkey/login", 200, fields{"challengeKey": issued["key"], "authentication": key.assertion(issued["challenge"].(string))})
	a.l.check(a.cookie != "", "登入後沒有收到 Cookie")
	a.api("GET", "/api/auth/me", 200, nil)
}

func newTransaction(note string) fields {
	return fields{"type": "expense", "amount": 197.5, "date": "2026-12-01", "note": note}
}

func (a *app) addTransaction(note string) string {
	id, _ := a.api("POST", "/api/transactions", 201, newTransaction(note))["id"].(string)
	a.l.check(id != "", "新增交易沒有回傳編號")
	return id
}

func (a *app) hasTransaction(note string) bool {
	_, content, _, err := a.send("GET", "/api/transactions?pageSize=100", "application/json", nil)
	a.l.must(err, "讀取交易")
	return bytes.Contains(content, []byte(note))
}

// photo 產生一張 side × side 的雜訊圖片，壓縮不了，大小約為 side² × 3 位元組。
func photo(side int) []byte {
	img := image.NewNRGBA(image.Rect(0, 0, side, side))
	_, _ = rand.Read(img.Pix)
	for i := 3; i < len(img.Pix); i += 4 {
		img.Pix[i] = 255
	}
	var out bytes.Buffer
	_ = png.Encode(&out, img)
	return out.Bytes()
}

// upload 上傳照片，回傳之後讀取的網址。
func (a *app) upload(tx string, body []byte) string {
	var form bytes.Buffer
	w := multipart.NewWriter(&form)
	part, err := w.CreatePart(textproto.MIMEHeader{
		"Content-Disposition": {`form-data; name="photos"; filename="photo.png"`}, "Content-Type": {"image/png"},
	})
	a.l.must(err, "產生表單")
	_, _ = part.Write(body)
	_ = w.Close()
	path := "/api/transactions/" + tx + "/attachments"
	status, content, _, err := a.send("POST", path, w.FormDataContentType(), &form)
	a.l.must(err, "上傳照片")
	var out struct {
		Attachments []struct {
			ID string `json:"id"`
		} `json:"attachments"`
	}
	a.l.check(status == 201 && json.Unmarshal(content, &out) == nil && len(out.Attachments) == 1, "上傳照片得到 %d %.300s", status, content)
	return path + "/" + out.Attachments[0].ID + "/file"
}

func (a *app) checkPhoto(path string, want []byte) {
	status, content, _, err := a.send("GET", path, "application/json", nil)
	a.l.must(err, "讀取照片")
	a.l.check(status == 200 && bytes.Equal(content, want), "讀回的照片得到 %d，%d 位元組，應為 %d 位元組", status, len(content), len(want))
}

// passkey 是軟體做的 Passkey。
type passkey struct {
	id    []byte
	key   *ecdsa.PrivateKey
	count uint32
}

func newPasskey() *passkey {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		panic(err)
	}
	id := make([]byte, 32)
	_, _ = rand.Read(id)
	return &passkey{id: id, key: key}
}

var b64 = base64.RawURLEncoding.EncodeToString

func ceremony(kind, challenge string, flags byte, count uint32) (client, data []byte) {
	client = fmt.Appendf(nil, `{"type":%q,"challenge":%q,"origin":%q,"crossOrigin":false}`, kind, challenge, origin)
	host := sha256.Sum256([]byte(siteHost))
	return client, binary.BigEndian.AppendUint32(append(host[:], flags), count)
}

func (p *passkey) registration(challenge string) fields {
	client, data := ceremony("webauthn.create", challenge, 0x45, 0)
	data = append(append(append(data, make([]byte, 16)...), 0, byte(len(p.id))), p.id...)
	public, err := x509.MarshalPKIXPublicKey(&p.key.PublicKey)
	if err != nil {
		panic(err)
	}
	return fields{"id": b64(p.id), "response": fields{
		"clientDataJSON": b64(client), "authenticatorData": b64(data), "publicKey": b64(public), "publicKeyAlgorithm": -7, "transports": []string{"internal"},
	}}
}

func (p *passkey) assertion(challenge string) fields {
	p.count++
	client, data := ceremony("webauthn.get", challenge, 5, p.count)
	hash := sha256.Sum256(client)
	digest := sha256.Sum256(append(bytes.Clone(data), hash[:]...))
	signature, err := ecdsa.SignASN1(rand.Reader, p.key, digest[:])
	if err != nil {
		panic(err)
	}
	return fields{"id": b64(p.id), "response": fields{"clientDataJSON": b64(client), "authenticatorData": b64(data), "signature": b64(signature)}}
}

// memory 是容器目前使用的記憶體，單位 MB。
func (a *app) memory() string {
	return strings.TrimSpace(strings.SplitN(a.l.docker("stats", "--no-stream", "--format", "{{.MemUsage}}", a.name), "/", 2)[0])
}
