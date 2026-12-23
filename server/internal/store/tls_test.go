package store_test

import (
	"crypto/tls"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// SEC-10：憑證不受信任時拒絕連線，帳號密碼不能送出去。
func TestUntrustedCertificateIsRejected(t *testing.T) {
	t.Parallel()
	web := httptest.NewTLSServer(http.NotFoundHandler()) // 只借用它的自簽憑證
	defer web.Close()
	ca := filepath.Join(t.TempDir(), "ca.pem")
	if err := os.WriteFile(ca, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: web.Certificate().Raw}), 0o600); err != nil {
		t.Fatal(err)
	}
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = l.Close() }()
	trusted := make(chan bool) // 每次連線回報用戶端是否信任憑證並送出登入訊息
	go func() {
		for {
			conn, err := l.Accept()
			if err != nil {
				return
			}
			request := make([]byte, 8)
			_, _ = io.ReadFull(conn, request) // SSLRequest
			_, _ = conn.Write([]byte("S"))
			secure := tls.Server(conn, &tls.Config{Certificates: web.TLS.Certificates, MinVersion: tls.VersionTLS12})
			n, _ := secure.Read(make([]byte, 1024))
			_ = conn.Close()
			trusted <- n > 0
		}
	}()
	base := "postgres://user:hunter2@" + l.Addr().String() + "/a"
	for _, c := range []struct {
		name string
		env  map[string]string
		want bool
	}{
		{"require", map[string]string{"DATABASE_URL": base + "?sslmode=require"}, false},
		{"prefer", map[string]string{"DATABASE_URL": base + "?sslmode=prefer"}, false},
		{"環境變數要求加密", map[string]string{"DATABASE_URL": base, "PGSSLMODE": "require"}, false},
		{"讀不到額外的憑證", map[string]string{"DATABASE_URL": base + "?sslmode=require", "NODE_EXTRA_CA_CERTS": ca + ".missing"}, false},
		{"額外信任的憑證", map[string]string{"DATABASE_URL": base + "?sslmode=require", "NODE_EXTRA_CA_CERTS": ca}, true},
		{"連線字串指定的憑證", map[string]string{"DATABASE_URL": base + "?sslrootcert=" + ca}, true},
		{"明確不檢查", map[string]string{"DATABASE_URL": base + "?sslmode=no-verify"}, true},
	} {
		_, err := store.OpenDirect(t.Context(), config.FromMap(c.env))
		if got := <-trusted; got != c.want {
			t.Errorf("%s：信任憑證 = %v，應為 %v", c.name, got, c.want)
		}
		var unknown x509.UnknownAuthorityError
		if errors.As(err, &unknown) == c.want || !store.IsUnavailable(err) || strings.Contains(err.Error(), "hunter2") {
			t.Errorf("%s 得到 %v", c.name, err)
		}
	}
}
