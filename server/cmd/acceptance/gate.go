package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

// 程式只接受 MEGA S4 的 HTTPS 網址，所以在隔離的網路裡用同名的主機代替，憑證由測試用的 CA 簽發。
const (
	s3Region = "eu-central-1"
	s3Host   = "s3." + s3Region + ".s4.mega.io"
	gateDir  = "/gate"
)

// gate 放在 S3 服務前面負責 TLS，並可以攔住指定的請求，備份就會停在確定的階段。
type gate struct {
	mu      sync.Mutex
	method  string // 空字串代表全部放行
	path    string
	open    chan struct{}
	waiting int
}

func (g *gate) block(r *http.Request) {
	g.mu.Lock()
	if g.method != r.Method || !strings.Contains(r.URL.Path, g.path) {
		g.mu.Unlock()
		return
	}
	open := g.open
	g.waiting++
	g.mu.Unlock()
	select {
	case <-open:
	case <-r.Context().Done():
	}
	g.mu.Lock()
	g.waiting--
	g.mu.Unlock()
}

// control 是給測試程式的介面：/hold?method=PUT&path=/data/、/release、/waiting。
func (g *gate) control(w http.ResponseWriter, r *http.Request) {
	g.mu.Lock()
	defer g.mu.Unlock()
	switch r.URL.Path {
	case "/hold":
		g.method, g.path, g.open = r.FormValue("method"), r.FormValue("path"), make(chan struct{})
	case "/release":
		if g.method != "" {
			g.method = ""
			close(g.open)
		}
	case "/waiting":
		// nosemgrep: go.lang.security.audit.xss.no-fprintf-to-responsewriter.no-fprintf-to-responsewriter -- 只送出一個整數，也只有測試程式會讀
		_, _ = fmt.Fprint(w, g.waiting)
	default:
		http.NotFound(w, r)
	}
}

// serveGate 是在容器裡執行的部分。
func serveGate() error {
	g := &gate{}
	forward := &httputil.ReverseProxy{Rewrite: func(p *httputil.ProxyRequest) {
		p.SetURL(&url.URL{Scheme: "http", Host: "s3store:7070"})
		p.Out.Host = p.In.Host // 簽章包含主機名稱
	}}
	errs := make(chan error, 2)
	go func() {
		s := &http.Server{Addr: ":443", ReadHeaderTimeout: time.Minute, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			g.block(r)
			forward.ServeHTTP(w, r)
		})}
		errs <- s.ListenAndServeTLS(filepath.Join(gateDir, "server.pem"), filepath.Join(gateDir, "server.key"))
	}()
	go func() {
		s := &http.Server{Addr: ":8080", ReadHeaderTimeout: time.Minute, Handler: http.HandlerFunc(g.control)}
		errs <- s.ListenAndServe()
	}()
	return <-errs
}

// s3 是隔離的物件儲存。
type s3 struct {
	l          *lab
	gate       *container
	store      *container
	key        string
	secret     string
	passphrase string
	certs      string // 主機上放憑證的資料夾
}

const resticBucket, photoBucket = "restic-bucket", "photo-bucket"

func (l *lab) startS3() *s3 {
	s := &s3{l: l, key: "AKSMOKE" + random(6), secret: random(20), passphrase: "passphrase-" + random(12), certs: l.tempDir()}
	l.must(errors.Join(writeCerts(s.certs), os.Chmod(s.certs, 0o755)), "產生測試憑證")
	s.store = l.run("s3", s3Image, []string{
		"--network-alias", "s3store", "--env", "ROOT_ACCESS_KEY=" + s.key, "--env", "ROOT_SECRET_KEY=" + s.secret,
		"--volume", l.volume("s3") + ":/data",
	}, "--region", s3Region, "posix", "/data")
	s.store.exec("mkdir", "/data/"+resticBucket, "/data/"+photoBucket)
	self, err := os.Executable()
	l.must(err, "找不到測試程式自己")
	s.gate = l.run("gate", postgres17, []string{
		"--network-alias", s3Host, "--volume", s.certs + ":" + gateDir + ":ro", "--volume", self + ":/acceptance:ro", "--entrypoint", "/acceptance",
	}, "s3-gate")
	l.eventually(30*time.Second, "S3 服務啟動", func() bool {
		r, err := http.NewRequestWithContext(l.ctx, "GET", "http://"+s.gate.ip+":8080/waiting", nil)
		l.must(err, "產生請求")
		resp, err := client.Do(r)
		if err != nil {
			return false
		}
		_ = resp.Body.Close()
		return true
	})
	l.eventually(30*time.Second, "建立備份庫", func() bool { _, err := s.try("init"); return err == nil })
	return s
}

func (s *s3) command(path string) string {
	r, err := http.NewRequestWithContext(s.l.ctx, "POST", "http://"+s.gate.ip+":8080"+path, nil)
	s.l.must(err, "產生請求")
	resp, err := client.Do(r)
	s.l.must(err, "控制 S3")
	defer func() { _ = resp.Body.Close() }()
	b, err := io.ReadAll(resp.Body)
	s.l.must(err, "控制 S3")
	return string(b)
}

func (s *s3) hold(method, path string) {
	s.command("/hold?method=" + method + "&path=" + url.QueryEscape(path))
}
func (s *s3) release() { s.command("/release") }
func (s *s3) waiting() int {
	n, err := strconv.Atoi(s.command("/waiting"))
	s.l.must(err, "控制 S3")
	return n
}

// trust 讓容器信任測試用的 CA。程式自己的連線用 NODE_EXTRA_CA_CERTS，
// restic 不認得這個變數，要用 SSL_CERT_FILE。
func (s *s3) trust() []string {
	return []string{
		"--volume", s.certs + "/ca.pem:/test-ca.pem:ro", "--env", "NODE_EXTRA_CA_CERTS=/test-ca.pem", "--env", "SSL_CERT_FILE=/test-ca.pem",
	}
}

// environment 是應用程式的備份與照片設定。
func (s *s3) environment() []string {
	return append(s.trust(),
		"--env", "ASSETPILOT_RESTIC_ENDPOINT=https://"+s3Host, "--env", "ASSETPILOT_RESTIC_REGION="+s3Region, "--env", "ASSETPILOT_RESTIC_BUCKET="+resticBucket,
		"--env", "ASSETPILOT_RESTIC_ACCESS_KEY_ID="+s.key, "--env", "ASSETPILOT_RESTIC_SECRET_ACCESS_KEY="+s.secret, "--env", "ASSETPILOT_RESTIC_PASSWORD="+s.passphrase,
		"--env", "MEGA_S4_ENDPOINT=https://"+s3Host, "--env", "MEGA_S4_REGION="+s3Region, "--env", "MEGA_S4_BUCKET="+photoBucket,
		"--env", "MEGA_S4_ACCESS_KEY_ID="+s.key, "--env", "MEGA_S4_SECRET_ACCESS_KEY="+s.secret)
}

// resticArgs 是在另一個容器執行 restic 的參數，用映像裡的同一個版本。
func (s *s3) resticArgs(extra ...string) []string {
	args := append([]string{"run", "--rm", "--network", s.l.network, "--platform", s.l.platform, "--entrypoint", "restic"}, s.trust()...)
	args = append(args,
		"--env", "RESTIC_REPOSITORY=s3:https://"+s3Host+"/"+resticBucket+"/assetpilot", "--env", "RESTIC_PASSWORD="+s.passphrase,
		"--env", "AWS_ACCESS_KEY_ID="+s.key, "--env", "AWS_SECRET_ACCESS_KEY="+s.secret, "--env", "AWS_DEFAULT_REGION="+s3Region)
	return append(append(args, extra...), s.l.image, "--no-cache", "-o", "s3.bucket-lookup=path")
}

func (s *s3) try(args ...string) (string, error) {
	return s.l.try(append(s.resticArgs(), args...)...)
}

func (s *s3) restic(args ...string) string {
	out, err := s.try(args...)
	s.l.must(err, "restic "+args[0])
	return out
}

// writeCerts 建立只給這次測試使用的 CA 與伺服器憑證。
func writeCerts(dir string, hosts ...string) error {
	if len(hosts) == 0 {
		hosts = []string{s3Host}
	}
	now := time.Now()
	caKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return err
	}
	ca := &x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "AssetPilot smoke test CA"}, NotBefore: now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour),
		IsCA: true, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign,
	}
	caDER, err := x509.CreateCertificate(rand.Reader, ca, ca, &caKey.PublicKey, caKey)
	if err != nil {
		return err
	}
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return err
	}
	leaf := &x509.Certificate{
		SerialNumber: big.NewInt(2), Subject: pkix.Name{CommonName: hosts[0]}, DNSNames: hosts, NotBefore: ca.NotBefore, NotAfter: ca.NotAfter,
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, leaf, ca, &key.PublicKey, caKey)
	if err != nil {
		return err
	}
	keyDER, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		return err
	}
	write := func(name, kind string, der []byte) error {
		// 容器裡用不同的帳號讀取，這些都只是測試憑證。
		return os.WriteFile(filepath.Join(dir, name), pem.EncodeToMemory(&pem.Block{Type: kind, Bytes: der}), 0o644)
	}
	return errors.Join(write("ca.pem", "CERTIFICATE", caDER), write("server.pem", "CERTIFICATE", der), write("server.key", "PRIVATE KEY", keyDER))
}
