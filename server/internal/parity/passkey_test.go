package parity

import (
	"encoding/json/v2"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/passkey"
)

func TestLocalPasskeyCeremonies(t *testing.T) {
	s := &Side{vars: map[string]string{}}
	registerChallenge, loginChallenge := strings.Repeat("A", 24), strings.Repeat("B", 24)
	prepare := func(challenge string) {
		s.vars["ownerChallenge"] = challenge
		s.vars["ownerChallengeKey"] = "ba18412e-7394-4af7-8939-3b932e3bda05"
	}
	c := Case{Method: "POST", Path: "/api/account/passkey/register", Passkey: "owner", Headers: map[string]string{
		"Origin": "https://example.test", "Cookie": "authToken={{ownerToken}}",
	}}
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("missing challenge accepted")
	}
	prepare(registerChallenge)
	wrong := c
	wrong.Passkey = "viewer"
	if _, err := s.passkeyRequest(wrong); err == nil {
		t.Fatal("different member accepted")
	}
	registration, err := s.passkeyRequest(c)
	if err != nil {
		t.Fatal(err)
	}
	var response struct {
		Registration passkey.Registration `json:"registration"`
	}
	if json.Unmarshal(registration, &response) != nil || !opaqueSize(response.Registration.ID, 32) {
		t.Fatal("invalid test credential")
	}
	credential, err := passkey.VerifyRegistration(response.Registration, registerChallenge, "https://example.test")
	if err != nil || credential.ID != response.Registration.ID || credential.Counter != 0 {
		t.Fatalf("本機裝置註冊失敗：%v", err)
	}
	for label, change := range map[string]func(*passkey.Registration){
		"憑證識別碼不同":  func(r *passkey.Registration) { r.ID = "AA" },
		"驗證器資料截斷":  func(r *passkey.Registration) { r.Response.AuthenticatorData = r.Response.AuthenticatorData[:76] },
		"公鑰格式錯誤":   func(r *passkey.Registration) { r.Response.PublicKey = "AA" },
		"公鑰與演算法不同": func(r *passkey.Registration) { r.Response.PublicKeyAlgorithm = -257 },
	} {
		t.Run(label, func(t *testing.T) {
			r := response.Registration
			change(&r)
			if got, err := passkey.VerifyRegistration(r, registerChallenge, "https://example.test"); err == nil || got.ID != "" || got.PublicKey != "" {
				t.Fatal("註冊資料不完整或不一致，應拒絕且不回傳憑證")
			}
		})
	}
	if _, err := passkey.VerifyRegistration(response.Registration, registerChallenge, ""); err == nil {
		t.Fatal("缺少伺服器信任來源時應拒絕註冊")
	}
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("registration challenge reused")
	}
	c.Path = "/api/auth/passkey/login"
	prepare(loginChallenge)
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("missing server credential accepted")
	}
	s.vars["ownerCredential"] = response.Registration.ID
	prepare(loginChallenge)
	login, err := s.passkeyRequest(c)
	if err != nil {
		t.Fatal(err)
	}
	var request struct {
		Authentication passkey.Assertion `json:"authentication"`
	}
	if err := json.Unmarshal(login, &request); err != nil {
		t.Fatal(err)
	}
	counter, err := passkey.Verify(request.Authentication, credential, loginChallenge, "https://example.test")
	if err != nil || counter != 1 {
		t.Fatalf("用剛註冊的公鑰登入失敗，計數器 %d：%v", counter, err)
	}
	if _, err := passkey.Verify(request.Authentication, credential, registerChallenge, "https://example.test"); err == nil {
		t.Fatal("登入不能使用註冊挑戰碼")
	}
	if _, err := s.passkeyRequest(c); err == nil {
		t.Fatal("authentication challenge reused")
	}
}
