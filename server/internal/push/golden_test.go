package push

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/noderef"
)

func rejection(t *testing.T, err error) string {
	t.Helper()
	var reject *httpapi.RejectError
	if !errors.As(err, &reject) || reject.Response.Status != 400 {
		t.Fatalf("應以 400 拒絕，得到 %v", err)
	}
	var body coded
	if err := json.Unmarshal(reject.Response.Body, &body); err != nil {
		t.Fatal(err)
	}
	return body.Error
}

func TestSubscriptionMatchesNode(t *testing.T) {
	accepted, reasons := 0, map[string]int{}
	for _, c := range golden.Load[struct{ Body, Endpoint, P256dh, Auth, Host, Error string }](t, "push-subscription") {
		sub, err := parseSubscription(jsin.Read(strings.NewReader(c.Body), maxBody))
		got := ""
		if err != nil {
			got, sub = rejection(t, err), subscription{}
		}
		if got != c.Error || sub != (subscription{c.Endpoint, c.P256dh, c.Auth}) {
			t.Fatalf("%.300s\nGo   %+v %s\nNode %s %s", c.Body, sub, got, c.Endpoint, c.Error)
		}
		if err != nil {
			reasons[got]++
			continue
		}
		accepted++
		if to, _ := parseEndpoint(sub.endpoint); to.host != c.Host {
			t.Fatalf("%s 的網域是 %s，Node 是 %s", sub.endpoint, to.host, c.Host)
		}
	}
	if accepted < 500 || len(reasons) != 8 {
		t.Errorf("案例不完整：接受 %d 筆，拒絕原因 %v", accepted, reasons)
	}
}

func TestSubjectMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Env map[string]string
		Out string
	}](t, "push-subject") {
		c.Env["NODE_ENV"] = "test"
		if got := subject(config.FromMap(c.Env)); got != c.Out {
			t.Fatalf("%v 得到 %s，Node 是 %s", c.Env, got, c.Out)
		}
	}
}

func TestEventMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct{ Category, Ref, Date, Key, Payload string }](t, "push-event") {
		event := map[string]Event{
			billDue: billDueEvent(c.Ref, c.Date), budgetExceeded: budgetEvent(c.Ref, c.Date[:7]), dividend: dividendEvent(c.Ref),
		}[c.Category]
		payload, err := event.notification().encode()
		if err != nil || event != (Event{c.Category, c.Key}) || string(payload) != c.Payload {
			t.Fatalf("得到 %+v %s，Node 是 %s %s", event, payload, c.Key, c.Payload)
		}
	}
}

// open 是瀏覽器端的解密，只給測試用。
func open(t *testing.T, private *ecdh.PrivateKey, secret, body []byte) []byte {
	t.Helper()
	must := func(b []byte, err error) []byte {
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	salt, local, sealed := body[:16], body[21:86], body[86:]
	sender, err := ecdh.P256().NewPublicKey(local)
	if err != nil {
		t.Fatal(err)
	}
	shared := must(private.ECDH(sender))
	input := must(hkdf.Key(sha256.New, shared, secret, "WebPush: info\x00"+string(private.PublicKey().Bytes())+string(local), 32))
	block, err := aes.NewCipher(must(hkdf.Key(sha256.New, input, salt, "Content-Encoding: aes128gcm\x00", 16)))
	if err != nil {
		t.Fatal(err)
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		t.Fatal(err)
	}
	plain := must(gcm.Open(nil, must(hkdf.Key(sha256.New, input, salt, "Content-Encoding: nonce\x00", 12)), sealed, nil))
	if plain[len(plain)-1] != 2 {
		t.Fatal("最後一段的結尾應為 2")
	}
	return plain[:len(plain)-1]
}

func TestEncryptionMatchesNode(t *testing.T) {
	refused := 0
	for _, c := range golden.Load[struct {
		Bad, Secret, Plain, Error string
		Public                    string `json:"$public"`
		Private                   string `json:"$private"`
		Message                   string `json:"$message"`
		Size                      int
	}](t, "push-encryption") {
		public := c.Public
		if c.Bad != "" {
			public = c.Bad
		}
		body, err := encrypt(public, c.Secret, []byte(c.Plain))
		if c.Error != "" {
			refused++
			if err == nil || err.Error() != c.Error {
				t.Fatalf("得到 %v，Node 是 %s", err, c.Error)
			}
			continue
		}
		if err != nil {
			t.Fatal(err)
		}
		private, err := ecdh.P256().NewPrivateKey(decodeKey(c.Private))
		if err != nil {
			t.Fatal(err)
		}
		fromNode, err := base64.StdEncoding.DecodeString(c.Message)
		if err != nil {
			t.Fatal(err)
		}
		if got := open(t, private, decodeKey(c.Secret), fromNode); string(got) != c.Plain {
			t.Fatalf("解不開 Node 的訊息：%q", got)
		}
		if got := open(t, private, decodeKey(c.Secret), body); string(got) != c.Plain || len(body) != c.Size {
			t.Fatalf("Go 的訊息解開後是 %q，長度 %d，Node 是 %d", got, len(body), c.Size)
		}
		if !bytes.Equal(body[16:21], fromNode[16:21]) {
			t.Fatalf("檔頭 %x，Node 是 %x", body[16:21], fromNode[16:21])
		}
	}
	if refused < 100 {
		t.Errorf("只有 %d 筆拒絕的案例", refused)
	}
	if _, err := encrypt(validKey, validAuth, make([]byte, recordSize-17)); err != nil {
		t.Errorf("剛好放滿一段應可加密：%v", err)
	}
	if _, err := encrypt(validKey, validAuth, make([]byte, recordSize-16)); err == nil {
		t.Error("超過一段應拒絕")
	}
}

// Go 實際送出的請求，由 Node 端 web-push 使用的套件解密並驗證簽章。
func TestNodeOpensDelivery(t *testing.T) {
	type input struct {
		Body          string `json:"body"`
		PrivateKey    string `json:"privateKey"`
		Auth          string `json:"auth"`
		Authorization string `json:"authorization"`
	}
	to := &service{}
	s := replica(nil, to, map[string]string{"APP_URL": "https://asset.example.com"})
	hosts := []string{"fcm.googleapis.com", "web.push.apple.com", "UPDATES.push.services.mozilla.com:443", "wns2-a.notify.windows.com"}
	var inputs []input
	for i := range 40 {
		key, err := ecdh.P256().GenerateKey(rand.Reader)
		if err != nil {
			t.Fatal(err)
		}
		secret := make([]byte, 16)
		rand.Read(secret)
		sub := subscription{"https://" + hosts[i%len(hosts)] + "/send/a?b=c#d", base64.RawURLEncoding.EncodeToString(key.PublicKey().Bytes()), base64.RawURLEncoding.EncodeToString(secret)}
		if err := s.send(t.Context(), testKeys, sub, []byte(strings.Repeat("通知", i)+"🌕")); err != nil {
			t.Fatal(err)
		}
		m := to.sent[i]
		if m.url != "https://"+strings.ToLower(strings.TrimSuffix(hosts[i%len(hosts)], ":443"))+"/send/a?b=c" || m.header.Get("TTL") != "43200" ||
			m.header.Get("Urgency") != "normal" || m.header.Get("Content-Encoding") != "aes128gcm" || m.header.Get("Content-Type") != "application/octet-stream" {
			t.Fatalf("請求不正確：%s %v", m.url, m.header)
		}
		inputs = append(inputs, input{b64(m.body), base64.RawURLEncoding.EncodeToString(key.Bytes()), sub.auth, m.authorization})
	}
	payload, err := json.Marshal(inputs)
	if err != nil {
		t.Fatal(err)
	}
	cmd := noderef.Command(t, t.Context(), "push-receiver.mjs")
	cmd.Stdin = bytes.NewReader(payload)
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	b, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 解不開：%v\n%s", err, stderr.String())
	}
	var out []struct {
		Plain    string `json:"plain"`
		Key      string `json:"key"`
		Verified bool   `json:"verified"`
		Leaked   bool   `json:"leaked"`
		Header   struct {
			Typ string `json:"typ"`
			Alg string `json:"alg"`
		} `json:"header"`
		Claims struct {
			Aud string `json:"aud"`
			Sub string `json:"sub"`
			Exp int64  `json:"exp"`
		} `json:"claims"`
	}
	if err := json.Unmarshal(b, &out); err != nil || len(out) != len(inputs) {
		t.Fatalf("Node 回傳 %d 筆：%v", len(out), err)
	}
	for i, got := range out {
		origin := "https://" + strings.ToLower(strings.TrimSuffix(hosts[i%len(hosts)], ":443"))
		if got.Plain != strings.Repeat("通知", i)+"🌕" || !got.Verified || got.Leaked || got.Key != testKeys.public || got.Header.Alg != "ES256" || got.Header.Typ != "JWT" ||
			got.Claims.Aud != origin || got.Claims.Sub != "https://asset.example.com" || got.Claims.Exp != noon.Add(12*time.Hour).Unix() {
			t.Fatalf("第 %d 則：%+v", i, got)
		}
	}
	// 舊的 GCM 端點不附簽章，和 web-push 相同。
	if err := s.send(t.Context(), testKeys, subscription{"https://android.googleapis.com/gcm/send/x", validKey, validAuth}, []byte("x")); err != nil {
		t.Fatal(err)
	}
	if last := to.sent[len(to.sent)-1]; last.authorization != "" {
		t.Error("GCM 端點不應附上 VAPID 簽章")
	}
}
