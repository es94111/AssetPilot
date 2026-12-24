package mcpauth

import (
	"context"
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/tls"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"net/url"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// provider 是假的 AI 工具網站，憑證簽給 example.com。測試不連外網。
type provider struct {
	*httptest.Server
	hits   atomic.Int64
	dialed atomic.Value // 最後一次連線的位址
	seen   atomic.Pointer[http.Request]
}

func newProvider(t *testing.T, s *Service, h http.HandlerFunc, addresses ...string) *provider {
	t.Helper()
	p := &provider{}
	p.Server = httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		p.hits.Add(1)
		p.seen.Store(r)
		h(w, r)
	}))
	t.Cleanup(p.Close)
	p.Config.ErrorLog = nil
	s.out.tls = &tls.Config{RootCAs: p.Client().Transport.(*http.Transport).TLSClientConfig.RootCAs, MinVersion: tls.VersionTLS12}
	s.out.lookup = func(context.Context, string) ([]netip.Addr, error) {
		out := make([]netip.Addr, len(addresses))
		for i, a := range addresses {
			out[i] = netip.MustParseAddr(a)
		}
		return out, nil
	}
	s.out.dial = func(ctx context.Context, network, address string) (net.Conn, error) {
		p.dialed.Store(address)
		return new(net.Dialer).DialContext(ctx, network, p.Listener.Addr().String())
	}
	return p
}

func jsonReply(body string) http.HandlerFunc {
	return func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(body))
	}
}

// 對應 tests/lib/mcpOAuth.test.ts 的「JWKS request pins a resolved address and preserves the TLS host」。
func TestFetchPinsResolvedAddress(t *testing.T) {
	s := newSite(t, nil).Service
	p := newProvider(t, s, jsonReply(`{"keys":[]}`), "2606:4700:4700::1111", "1.1.1.1")
	if _, _, err := s.out.fetch(t.Context(), "https://example.com:8443/keys?version=1", "Client JWKS", 100, "application/json, application/jwk-set+json"); err != nil {
		t.Fatal(err)
	}
	r := p.seen.Load()
	if p.dialed.Load() != "1.1.1.1:8443" || r.Host != "example.com:8443" || r.RequestURI != "/keys?version=1" || r.TLS.ServerName != "example.com" ||
		r.Header.Get("Accept") != "application/json, application/jwk-set+json" || r.UserAgent() != "AssetPilot-MCP-OAuth/1.0" || r.Header.Get("Accept-Encoding") != "" {
		t.Errorf("連到 %v，請求 %s %s %v", p.dialed.Load(), r.Host, r.RequestURI, r.Header)
	}
	// 憑證不是簽給這個網域時拒絕，不能因為連的是 IP 就略過檢查。
	if _, _, err := s.out.fetch(t.Context(), "https://other.example/keys", "Client JWKS", 100, "application/json"); err == nil || err.Error() != "Unable to retrieve client jwks" {
		t.Errorf("憑證不符得到 %v", err)
	}
}

func TestFetchRefusals(t *testing.T) {
	s := newSite(t, nil).Service
	const label = "Client metadata document"
	reply := func(status int, contentType, body string) http.HandlerFunc {
		return func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", contentType)
			w.WriteHeader(status)
			_, _ = w.Write([]byte(body))
		}
	}
	for want, c := range map[string]struct {
		h       http.HandlerFunc
		address string
	}{
		label + " endpoint returned HTTP 204": {reply(204, "", ""), "1.1.1.1"},
		label + " endpoint must return JSON":  {reply(200, "text/html", "{}"), "1.1.1.1"},
		label + " is too large":               {reply(200, "application/json", `"`+strings.Repeat("x", 99)+`"`), "1.1.1.1"},
		label + " is not valid JSON":          {reply(200, "application/x+json", "{"), "1.1.1.1"},
		label + " endpoint returned HTTP 302": {func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, "http://127.0.0.1/", http.StatusFound)
		}, "1.1.1.1"},
	} {
		p := newProvider(t, s, c.h, c.address)
		if _, _, err := s.out.fetch(t.Context(), "https://example.com/c.json", label, 100, "application/json"); err == nil || err.Error() != want {
			t.Errorf("得到 %v，應為 %s", err, want)
		}
		if p.hits.Load() != 1 {
			t.Errorf("%s 連了 %d 次", want, p.hits.Load())
		}
	}
	// 只要有一個 IP 不是公開位址就完全不連線。
	for _, addresses := range [][]string{{"127.0.0.1"}, {"1.1.1.1", "10.0.0.1"}, {"::1"}, {"::ffff:169.254.169.254"}, {"fd00::1"}, {"2002:7f00:1::1"}, {}} {
		p := newProvider(t, s, jsonReply("{}"), addresses...)
		if _, _, err := s.out.fetch(t.Context(), "https://example.com/c.json", label, 100, ""); err == nil || err.Error() != label+" hostname does not resolve exclusively to public addresses" || p.dialed.Load() != nil {
			t.Errorf("%v 得到 %v，連到 %v", addresses, err, p.dialed.Load())
		}
	}
	for _, address := range []string{"https://127.0.0.1/", "https://[::1]/", "https://2130706433/"} {
		if _, _, err := s.out.fetch(t.Context(), address, label, 100, ""); err == nil || !strings.Contains(err.Error(), "public addresses") {
			t.Errorf("%s 得到 %v", address, err)
		}
	}
	s.out.lookup = func(context.Context, string) ([]netip.Addr, error) { return nil, errors.New("查不到") }
	if _, _, err := s.out.fetch(t.Context(), "https://example.com/c.json", label, 100, ""); err == nil || err.Error() != "Unable to resolve the client metadata document hostname" {
		t.Errorf("查不到網域得到 %v", err)
	}
	for _, bad := range []string{"http://example.com/", "https://u:p@example.com/", "https://example.com/#x"} {
		if _, _, err := s.out.fetch(t.Context(), bad, label, 100, ""); err == nil || err.Error() != label+" URL must use HTTPS without credentials or a fragment" {
			t.Errorf("%s 得到 %v", bad, err)
		}
	}
}

func TestMaxAge(t *testing.T) {
	for header, want := range map[string]time.Duration{
		"": 0, "no-store": 0, "public, No-Cache": 0, "public": 5 * time.Minute, "public, max-age=60": time.Minute, "max-age=0": 0, "MAX-AGE=99999": time.Hour, "s-maxage=9": 5 * time.Minute, "max-age=99999999999": time.Hour,
	} {
		if got := maxAge(header); got != want {
			t.Errorf("%q 得到 %v，應為 %v", header, got, want)
		}
	}
}

// ChatGPT 的連線方式：client_id 是描述檔的網址，用 private_key_jwt 證明身分。
func TestMetadataClientWithPrivateKey(t *testing.T) {
	db := testdb.New(t)
	s := newSite(t, db)
	newUsers(t, db, "u1")
	const clientID = "https://example.com/oauth/client.json"
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	kid, keyHits, metadataHits := "first", 0, 0
	newProvider(t, s.Service, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "max-age=600")
		if r.URL.Path == "/keys" {
			keyHits++
			_ = json.NewEncoder(w).Encode(object{"keys": []object{{"kty": "RSA", "kid": kid, "use": "sig", "alg": "RS256",
				"n": base64.RawURLEncoding.EncodeToString(key.N.Bytes()), "e": base64.RawURLEncoding.EncodeToString(big.NewInt(int64(key.E)).Bytes())}}})
			return
		}
		metadataHits++
		_ = json.NewEncoder(w).Encode(object{"client_id": clientID, "client_name": "ChatGPT", "redirect_uris": []string{callback},
			"token_endpoint_auth_method": "private_key_jwt", "jwks_uri": "https://example.com/keys"})
	}, "1.1.1.1")
	sign := func(kid, jti string) string {
		part := func(v any) string { b, _ := json.Marshal(v); return base64.RawURLEncoding.EncodeToString(b) }
		at := s.d.Now().Unix()
		input := part(object{"alg": "RS256", "kid": kid}) + "." + part(object{"iss": clientID, "sub": clientID, "aud": appURL + "/api/oauth/token", "jti": jti, "iat": at, "exp": at + 300})
		sum := sha256.Sum256([]byte(input))
		signature, err := rsa.SignPKCS1v15(rand.Reader, key, crypto.SHA256, sum[:])
		if err != nil {
			t.Fatal(err)
		}
		return input + "." + base64.RawURLEncoding.EncodeToString(signature)
	}
	send := func(form url.Values, assertion string) (int, object) {
		form.Set("client_assertion_type", assertionType)
		form.Set("client_assertion", assertion)
		status, body, w := s.send(t, newRequest("POST", "/api/oauth/token", "", form))
		if want := status == 401; want != (w.Header().Get("WWW-Authenticate") == `Basic realm="AssetPilot MCP OAuth"`) {
			t.Errorf("%d 的 WWW-Authenticate 是 %q", status, w.Header().Get("WWW-Authenticate"))
		}
		return status, body
	}
	first := sign("first", "jti-0123456789-a")
	status, tokens := send(codeGrantForm(clientID, s.newCode(t, "u1", clientID)), first)
	if status != 200 || s.works(t, tokens["access_token"]).Name != "ChatGPT" {
		t.Fatalf("得到 %d %v", status, tokens)
	}
	status, body := send(refreshForm(clientID, tokens["refresh_token"]), first)
	expect(t, "重複使用簽章", status, body, 401, "invalid_client")
	kid = "second" // 對方換了金鑰，暫存的公鑰找不到時要重新讀取
	if status, body = send(refreshForm(clientID, tokens["refresh_token"]), sign("second", "jti-0123456789-b")); status != 200 {
		t.Errorf("換金鑰後得到 %d %v", status, body)
	}
	status, body = send(refreshForm(clientID, "x"), sign("missing", "jti-0123456789-c"))
	expect(t, "不存在的金鑰", status, body, 401, "invalid_client")
	if metadataHits != 1 || keyHits != 3 {
		t.Errorf("讀了 %d 次描述檔、%d 次公鑰", metadataHits, keyHits)
	}
	s.forward(11 * time.Minute)
	if _, err := s.Client(t.Context(), clientID); err != nil || metadataHits != 2 {
		t.Errorf("暫存到期後讀了 %d 次 %v", metadataHits, err)
	}
	if got, err := s.Client(t.Context(), "不是網址"); got != nil || err != nil {
		t.Errorf("得到 %+v %v", got, err)
	}
}

// 公鑰少於 2,048 位元就拒絕，剛好 2,048 位元可以用。
func TestWeakSigningKeyIsRejected(t *testing.T) {
	for bits, accepted := range map[uint]bool{1024: false, 2047: false, 2048: true} {
		n := new(big.Int).Lsh(big.NewInt(1), bits-1) // 最高位是 1，長度剛好是 bits
		jwk := map[string]any{"kid": "k", "kty": "RSA", "e": "AQAB", "n": base64.RawURLEncoding.EncodeToString(n.Bytes())}
		if _, err := signingKey([]any{jwk}, "k"); (err == nil) != accepted {
			t.Errorf("%d 位元得到 %v", bits, err)
		}
	}
}
