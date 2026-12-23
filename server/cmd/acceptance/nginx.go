package main

import (
	"bytes"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// httpsConfig 用管理後台上傳的憑證提供 HTTPS。資料夾名稱有空白，路徑要加引號。
const httpsConfig = `server {
    listen 443 ssl;
    ssl_certificate     "/assetpilot-data/SSL/Origin Certificates/server.pem";
    ssl_certificate_key "/assetpilot-data/SSL/Origin Certificates/server.key";
    location / { proxy_pass http://assetpilot:3000; }
}
`

// checkNginx 用專案附的 nginx.conf 放在前面，確認上傳大小、來源 IP 與憑證檔都正常。
func checkNginx(l *lab) {
	db, data := l.postgres("postgres", postgres17), l.volume("data")
	direct := l.startApp("app", l.image, db, "--network-alias", "assetpilot", "--volume", data+":/app/data")
	key := direct.setup()
	direct.login(key)
	certs := l.tempDir()
	l.must(writeCerts(certs), "產生測試憑證")
	direct.api("POST", "/api/admin/certs/origin", 200, fields{"cert": string(l.read(filepath.Join(certs, "server.pem"))), "key": string(l.read(filepath.Join(certs, "server.key")))})

	conf := l.tempDir()
	l.must(os.Chmod(conf, 0o755), "準備設定")
	l.must(os.WriteFile(filepath.Join(conf, "default.conf"), l.read(l.nginx), 0o644), "準備設定")
	l.must(os.WriteFile(filepath.Join(conf, "https.conf"), []byte(httpsConfig), 0o644), "準備設定")
	proxy := l.run("nginx", nginxImage, []string{"--volume", conf + ":/etc/nginx/conf.d:ro", "--volume", data + ":/assetpilot-data:ro"})
	a := &app{container: direct.container, db: db, base: "http://" + proxy.ip, header: http.Header{"X-Forwarded-For": {"198.51.100.77"}, "X-Real-Ip": {"198.51.100.78"}}}
	l.eventually(30*time.Second, "nginx 啟動", func() bool {
		l.check(proxy.running(), "nginx 沒有啟動：%s", proxy.logs())
		return a.status("/api/health") == 200
	})
	a.login(key)
	sessions, err := json.Marshal(a.api("GET", "/api/account/sessions", 200, nil))
	l.must(err, "讀取登入裝置")
	l.check(!strings.Contains(string(sessions), "198.51.100.77") && !strings.Contains(string(sessions), "198.51.100.78"), "偽造的來源 IP 被採用：%s", sessions)

	picture := photo(1800) // 約 9.7 MB，照片上限是 10 MiB
	a.checkPhoto(a.upload(a.addTransaction("經過 nginx 的交易"), picture), picture)
	size := func(path string, mb int, want int) string {
		var form bytes.Buffer
		w := multipart.NewWriter(&form)
		_ = w.WriteField("passphrase", "long-enough-passphrase")
		part, err := w.CreateFormFile("file", "backup.apb")
		l.must(err, "產生表單")
		_, _ = part.Write(make([]byte, mb<<20))
		_ = w.Close()
		status, content, _, err := a.send("POST", path, w.FormDataContentType(), &form)
		l.must(err, "上傳到 "+path)
		l.check(status == want, "%s 上傳 %d MB 得到 %d %.200s，應為 %d", path, mb, status, content, want)
		return string(content)
	}
	size("/api/transactions", 11, 413)
	a.login(key) // 整庫還原在登入超過五分鐘時會先要求確認身分
	for _, path := range []string{"/api/database/import", "/api/account/data-bundle"} {
		answer := size(path, 150, 400)
		l.check(strings.HasPrefix(answer, `{"`), "%s 的回應不是來自程式：%s", path, answer)
		size(path, 202, 413)
	}
	l.say("照片 %.1f MB 可以上傳，一般請求 11 MB 被擋下；整庫還原與資料包 150 MB 送得到程式，202 MB 被擋下；偽造的來源 IP 沒有被採用", float64(len(picture))/1e6)

	mode := proxy.exec("stat", "-c", "%a %u", "/assetpilot-data/SSL/Origin Certificates/server.pem", "/assetpilot-data/SSL/Origin Certificates/server.key")
	l.check(mode == "600 1001\n600 1001", "憑證檔的權限是 %q", mode)
	roots := x509.NewCertPool()
	l.check(roots.AppendCertsFromPEM(l.read(filepath.Join(certs, "ca.pem"))), "讀不到測試 CA")
	secure := &http.Client{Timeout: 10 * time.Second, Transport: &http.Transport{TLSClientConfig: &tls.Config{RootCAs: roots, ServerName: s3Host, MinVersion: tls.VersionTLS12}}}
	r, err := http.NewRequestWithContext(l.ctx, "GET", "https://"+proxy.ip+"/api/health", nil)
	l.must(err, "產生請求")
	resp, err := secure.Do(r)
	l.must(err, "HTTPS 連線")
	_ = resp.Body.Close()
	l.check(resp.StatusCode == 200, "HTTPS 得到 %d", resp.StatusCode)
	l.say("nginx 讀得到後台上傳的憑證（權限 0600、擁有者 1001），HTTPS 正常")
}
