package main

import (
	"crypto/rand"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math/big"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// Google、Apple 與通知辨識服務的替身。容器裡用真正的網域名稱連線，憑證由測試用的 CA 簽發，程式不需要任何修改。
const (
	googleClient = "sample.apps.googleusercontent.com"
	appleClient  = "com.assetpilot.assetpilot"
	aiHost       = "ai.sample.test"
	appleKeyID   = "sample-key"
)

var providerHosts = []string{"oauth2.googleapis.com", "www.googleapis.com", "appleid.apple.com", aiHost}

// serveProviders 是在容器裡執行的部分。Google 的授權碼就是要回傳的信箱。
func serveProviders() error {
	answer := func(w http.ResponseWriter, body any) {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(body)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST oauth2.googleapis.com/token", func(w http.ResponseWriter, r *http.Request) {
		if r.FormValue("client_id") != googleClient || !strings.Contains(r.FormValue("code"), "@") {
			w.WriteHeader(http.StatusBadRequest)
			answer(w, fields{"error": "invalid_grant"})
			return
		}
		answer(w, fields{"id_token": "sample", "access_token": base64.RawURLEncoding.EncodeToString([]byte(r.FormValue("code")))})
	})
	mux.HandleFunc("GET www.googleapis.com/oauth2/v3/userinfo", func(w http.ResponseWriter, r *http.Request) {
		email, _ := base64.RawURLEncoding.DecodeString(strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer "))
		answer(w, fields{"sub": "google-" + string(email), "email": string(email), "email_verified": true, "name": "Google 使用者"})
	})
	mux.HandleFunc("GET appleid.apple.com/auth/keys", func(w http.ResponseWriter, _ *http.Request) {
		keys, err := os.ReadFile(filepath.Join(gateDir, "apple.json"))
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		answer(w, json.RawMessage(keys))
	})
	mux.HandleFunc("POST "+aiHost+"/v1/chat/completions", func(w http.ResponseWriter, _ *http.Request) {
		content, _ := json.Marshal(fields{"kind": "purchase", "merchant": "測試商店", "amount": "75", "currency": "TWD", "occurredAt": nil, "timeEvidence": nil})
		answer(w, fields{"choices": []fields{{"message": fields{"content": string(content)}}}})
	})
	s := &http.Server{Addr: ":443", ReadHeaderTimeout: time.Minute, Handler: mux}
	return s.ListenAndServeTLS(filepath.Join(gateDir, "server.pem"), filepath.Join(gateDir, "server.key"))
}

// providers 啟動替身，回傳應用程式要加的參數，以及簽發 Apple 身分令牌的函式。
func (l *lab) providers() (args []string, apple func(nonce, subject, email string) string) {
	certs := l.tempDir()
	// nosemgrep: go.lang.security.audit.crypto.use_of_weak_rsa_key.use-of-weak-rsa-key -- 只在測試時冒充登入服務，每次重新產生，用完就丟
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	l.must(err, "產生 Apple 的測試金鑰")
	encode := base64.RawURLEncoding.EncodeToString
	jwks, err := json.Marshal(fields{"keys": []fields{{
		"kty": "RSA", "kid": appleKeyID, "use": "sig", "alg": "RS256", "n": encode(key.N.Bytes()), "e": encode(big.NewInt(int64(key.E)).Bytes()),
	}}})
	l.must(err, "產生 Apple 的公鑰")
	l.must(errors.Join(writeCerts(certs, providerHosts...), os.WriteFile(filepath.Join(certs, "apple.json"), jwks, 0o644), os.Chmod(certs, 0o755)), "產生測試憑證")
	self, err := os.Executable()
	l.must(err, "找不到測試程式自己")
	run := []string{"--volume", certs + ":" + gateDir + ":ro", "--volume", self + ":/acceptance:ro", "--entrypoint", "/acceptance"}
	for _, host := range providerHosts {
		run = append(run, "--network-alias", host)
	}
	c := l.run("providers", postgres17, run, "providers")
	l.eventually(20*time.Second, "登入服務的替身啟動", func() bool {
		l.check(c.running(), "替身沒有啟動。測試程式要用 CGO_ENABLED=0 建置，才能在精簡的映像裡執行")
		_, err := l.try("exec", c.name, "nc", "-z", "127.0.0.1", "443")
		return err == nil
	})
	return []string{"--volume", certs + "/ca.pem:/test-ca.pem:ro", "--env", "NODE_EXTRA_CA_CERTS=/test-ca.pem"}, func(nonce, subject, email string) string {
		now := time.Now()
		t := jwt.NewWithClaims(jwt.SigningMethodRS256, jwt.MapClaims{
			"iss": "https://appleid.apple.com", "aud": appleClient, "sub": subject, "email": email, "email_verified": "true",
			"nonce": nonce, "iat": now.Unix(), "exp": now.Add(5 * time.Minute).Unix(),
		})
		t.Header["kid"] = appleKeyID
		text, err := t.SignedString(key)
		l.must(err, "簽發 Apple 的身分令牌")
		return text
	}
}
