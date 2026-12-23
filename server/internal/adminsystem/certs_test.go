package adminsystem_test

import (
	"bytes"
	"crypto/ed25519"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"math/big"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const (
	origins = "/api/admin/certs/origin"
	key     = "-----BEGIN PRIVATE KEY-----\nMUST-NOT-LEAK\n-----END PRIVATE KEY-----"
)

// certificate 產生自簽的測試憑證。
func certificate(t *testing.T, name string) string {
	t.Helper()
	private := ed25519.NewKeyFromSeed(bytes.Repeat([]byte{1}, ed25519.SeedSize))
	template := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: name},
		NotBefore: time.UnixMilli(start), NotAfter: time.UnixMilli(start).AddDate(1, 0, 0)}
	der, err := x509.CreateCertificate(nil, template, template, private.Public(), private)
	if err != nil {
		t.Fatal(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))
}

func jsonBody(fields map[string]string) string {
	b, _ := json.Marshal(fields)
	return string(b)
}

func (s *site) file(name string) string {
	b, err := os.ReadFile(filepath.Join(s.ssl, "Origin Certificates", name))
	if err != nil {
		return ""
	}
	return string(b)
}

func TestCertificates(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	const empty = `{"originCert":null,"originKeyExists":false,"originCa":null}`
	s.want("root", "GET", "/api/admin/certs", "", 200, empty)
	if _, err := os.Stat(s.ssl); err == nil {
		t.Error("只是查看時不應建立資料夾")
	}
	first, second, ca := certificate(t, "first"), certificate(t, "second"), certificate(t, "ca")

	w := s.do("root", "POST", origins, jsonBody(map[string]string{"cert": "\n\n" + first + " \n\n", "key": key}))
	if w.Code != 200 || !strings.Contains(w.Body.String(), `"subject":"CN=first"`) || !strings.Contains(w.Body.String(), `"keyExists":true`) {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	if s.file("server.pem") != first || s.file("server.key") != key+"\n" {
		t.Errorf("檔案內容應去掉前後空白並以換行結尾")
	}
	if w := s.do("root", "POST", origins+"/ca", jsonBody(map[string]string{"cert": ca})); w.Code != 200 || strings.Contains(w.Body.String(), "keyExists") {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	entries, err := os.ReadDir(filepath.Join(s.ssl, "Origin Certificates"))
	if err != nil || len(entries) != 3 {
		t.Errorf("應只有三個檔案，不留暫存檔：%v %v", entries, err)
	}
	for _, e := range entries {
		if info, err := e.Info(); err != nil || info.Mode().Perm() != 0o600 {
			t.Errorf("%s 的權限是 %v（%v）", e.Name(), info.Mode(), err)
		}
	}
	if got, want := s.audits(), "root admin.cert.deploy {\"cert_type\":\"cert+key\"}\nroot admin.cert.deploy {\"cert_type\":\"origin_ca\"}"; !sameLines(got, want) {
		t.Errorf("稽核是 %s", got)
	}

	const parse = "憑證解析失敗：error:04800064:PEM routines::bad base64 decode"
	broken := "-----BEGIN CERTIFICATE-----\n!!\n-----END CERTIFICATE-----"
	s.want("root", "POST", origins, jsonBody(map[string]string{"cert": "x"}), 400, fail("憑證格式錯誤"))
	s.want("root", "POST", origins, jsonBody(map[string]string{"cert": broken}), 400, fail(parse))
	s.want("root", "POST", origins, jsonBody(map[string]string{"key": "x"}), 400, fail("私鑰格式錯誤"))
	s.want("root", "POST", origins+"/ca", `{}`, 400, fail("Origin CA 憑證格式錯誤，需為 PEM 格式"))
	s.want("root", "POST", origins+"/ca", jsonBody(map[string]string{"cert": broken}), 400, fail("Origin CA "+parse))
	if s.file("server.pem") != first || s.file("server.key") != key+"\n" || s.file("cloudflare-origin-ca.pem") != ca {
		t.Error("檢查沒過的內容不應改到現有檔案")
	}
	// 其中一個不對就都不寫入。Node 會先換掉憑證，和原本的私鑰配不起來。
	s.want("root", "POST", origins, jsonBody(map[string]string{"cert": second, "key": "x"}), 400, fail("私鑰格式錯誤"))
	if s.file("server.pem") != first || s.file("server.key") != key+"\n" {
		t.Error("私鑰格式錯誤時不應換掉憑證")
	}
	if got := s.audits(); got != "" {
		t.Errorf("被拒絕的請求不應留下稽核：%s", got)
	}
	if w := s.do("root", "POST", origins, `{}`); w.Code != 200 || s.audits() != `root admin.cert.deploy {"cert_type":"none"}` {
		t.Errorf("沒有內容時 Node 也回成功：%d %s", w.Code, w.Body)
	}

	// 刪除：預設只刪憑證，私鑰要另外確認，CA 不受影響。對應 adminDestructiveSafety.test.ts。
	s.want("root", "DELETE", origins, "", 200, `{"ok":true,"target":"cert","requiresRestart":true}`)
	s.want("root", "DELETE", origins+"?target=key", "", 400, fail("刪除 Origin 私鑰需帶 confirm=DELETE_ORIGIN_KEY 確認參數"))
	s.want("root", "DELETE", origins+"?target=ca&confirm=DELETE_ORIGIN_KEY", "", 400, fail("target 必須為 cert 或 key"))
	if s.file("server.pem") != "" || s.file("server.key") == "" || s.file("cloudflare-origin-ca.pem") == "" {
		t.Error("應只刪除憑證")
	}
	s.want("root", "DELETE", origins+"?target=key&confirm=DELETE_ORIGIN_KEY", "", 200, `{"ok":true,"target":"key","requiresRestart":true}`)
	if s.file("server.key") != "" || s.file("cloudflare-origin-ca.pem") == "" {
		t.Error("應只刪除私鑰")
	}
	s.want("root", "DELETE", origins+"/ca", "", 200, `{"ok":true,"requiresRestart":true}`)
	s.want("root", "DELETE", origins+"/ca", "", 200, `{"ok":true,"requiresRestart":true}`) // 已經刪除時也是成功
	s.want("root", "GET", "/api/admin/certs", "", 200, empty)
	if strings.Contains(s.log.String(), "MUST-NOT-LEAK") {
		t.Error("私鑰出現在紀錄裡")
	}
}

func sameLines(a, b string) bool {
	count := map[string]int{}
	for _, line := range strings.Split(a, "\n") {
		count[line]++
	}
	for _, line := range strings.Split(b, "\n") {
		count[line]--
	}
	for _, n := range count {
		if n != 0 {
			return false
		}
	}
	return true
}

func TestUnreadableCertificate(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	dir := filepath.Join(s.ssl, "Origin Certificates")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "server.pem"), []byte("壞掉的內容"), 0o600); err != nil {
		t.Fatal(err)
	}
	s.want("root", "GET", "/api/admin/certs", "", 200,
		`{"originCert":{"error":"憑證格式錯誤：error:0480006C:PEM routines::no start line"},"originKeyExists":false,"originCa":null}`)
}

// 連結指到 SSL_PATH 外面時，不可以寫到或刪到外面的檔案。
func TestCertificatesStayInFolder(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	outside := t.TempDir()
	if err := os.WriteFile(filepath.Join(outside, "server.key"), []byte("外面的檔案"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(s.ssl, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(outside, filepath.Join(s.ssl, "Origin Certificates")); err != nil {
		t.Fatal(err)
	}
	if w := s.do("root", "POST", origins, jsonBody(map[string]string{"cert": certificate(t, "x"), "key": key})); w.Code != 500 || strings.Contains(w.Body.String(), "MUST-NOT") {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	// 刪不掉時不能回報成功，否則管理員會以為私鑰已經不在。
	if w := s.do("root", "DELETE", origins+"?target=key&confirm=DELETE_ORIGIN_KEY", ""); w.Code != 500 || s.audits() != "" {
		t.Errorf("%d %s", w.Code, w.Body)
	}
	entries, err := os.ReadDir(outside)
	if b, readErr := os.ReadFile(filepath.Join(outside, "server.key")); err != nil || len(entries) != 1 || readErr != nil || string(b) != "外面的檔案" {
		t.Errorf("動到了 SSL_PATH 外面的檔案：%v %v %s", entries, err, b)
	}
}

// 20 個請求同時上傳不同的憑證，另外一直有人讀取。檔案永遠是其中完整的一份。
func TestCertificatesTogether(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	s := open(t, db, nil)
	certs := make([]string, testdb.Workers)
	for i := range certs {
		certs[i] = certificate(t, strings.Repeat("n", 50*(i%4)+1))
	}
	testdb.Warm(t, s.Deps.Store, testdb.Workers)
	responses := testdb.Contend(t, s.Deps.Store, s.Handler, func(i int) *http.Request {
		if i%4 == 3 {
			return s.request("root", "GET", "/api/admin/certs", "")
		}
		return s.request("root", "POST", origins, jsonBody(map[string]string{"cert": certs[i]}))
	})
	for i, w := range responses {
		if w.Code != 200 || strings.Contains(w.Body.String(), `"error"`) {
			t.Errorf("第 %d 個請求：%d %s", i, w.Code, w.Body)
		}
	}
	final, complete := s.file("server.pem"), false
	for _, c := range certs {
		complete = complete || c == final
	}
	if !complete {
		t.Errorf("最後的檔案不是任何一份完整的憑證：%q", final)
	}
}
