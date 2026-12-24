package main

import (
	"bytes"
	"cmp"
	"encoding/json"
	"fmt"
	"io"
	"maps"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"time"
)

// site 是一個讀取副本的 AssetPilot。
type site struct {
	*app
	r     *copyRun
	label string
	db    string // 使用哪一份副本
	files []string
	sent  atomic.Int64
}

// startSite 啟動映像。files 是空的時候建立新的資料與照片磁碟區。
func (r *copyRun) startSite(name, image, db string, files []string) *site {
	if files == nil {
		files = r.fileVolumes(name)
	}
	args := slices.Concat(files, []string{
		"--env", "DATABASE_URL=" + r.pg.url(db), "--env", "ALLOWED_ORIGINS=" + r.origin,
		// v6 的自動工作全部不執行。v7 沒有這個開關，靠副本裡關掉的排程，見 quieten。
		"--env", "ASSETPILOT_GO_JOBS=recurring,invoice-match,stock-recurring,stock-price,webhook,push,audit-prune,reports,restic,keyring",
	})
	if image == r.image {
		args = append(args, "--platform", r.platform)
	}
	return &site{app: &app{container: r.lab.run(name, image, args), db: r.pg}, r: r, label: name, db: db, files: files}
}

// fileVolumes 把金鑰與照片放進新的磁碟區，位置和正式環境相同。金鑰不經過命令列。
func (r *copyRun) fileVolumes(name string, without ...string) []string {
	dir := r.tempDir()
	var env strings.Builder
	for _, key := range slices.Sorted(maps.Keys(r.values)) {
		if value := r.env.Get(key); value != "" && !slices.Contains(without, key) {
			fmt.Fprintf(&env, "%s=%s\n", key, value)
		}
	}
	r.must(os.WriteFile(filepath.Join(dir, ".env"), []byte(env.String()), 0o600), "寫入設定")
	data, uploads := r.volume(name+"-data"), r.volume(name+"-uploads")
	mounts := []string{"--volume", dir + ":/from:ro", "--volume", data + ":/data", "--volume", uploads + ":/uploads"}
	script := "cp /from/.env /data/.env && mkdir -p /uploads/transaction-photos"
	if photos := r.photoFolder(); photos != "" {
		mounts = append(mounts, "--volume", photos+":/photos:ro")
		script += " && cp -a /photos/. /uploads/transaction-photos/"
	}
	r.docker(slices.Concat([]string{"run", "--rm", "--network", "none"}, mounts, []string{"--entrypoint", "sh", postgres17, "-c", script + " && chown -R 1001:1001 /data /uploads"})...)
	r.must(os.RemoveAll(dir), "刪除暫存的設定")
	return []string{"--volume", data + ":/app/data", "--volume", uploads + ":/app/uploads"}
}

// photoFolder 是本機照片的位置。Restic 快照的照片依識別碼存放，要先排回原本的路徑。
func (r *copyRun) photoFolder() string {
	if r.photos != "" {
		dir, err := filepath.Abs(r.photos)
		r.must(err, "照片的位置")
		_, err = os.Stat(dir)
		r.check(err == nil, "找不到照片資料夾")
		return dir
	}
	if r.snapshot == nil {
		return ""
	}
	dir := r.tempDir()
	for _, a := range r.snapshot.Attachments {
		if a.Storage != "local" || a.File == "" {
			continue
		}
		r.check(filepath.IsLocal(a.File) && filepath.IsLocal(a.LocalPath), "快照裡的照片路徑不對")
		b := r.read(filepath.Join(r.backup, a.File))
		r.check(sum(b) == a.SHA256, "快照裡有照片的雜湊不符")
		to := filepath.Join(dir, a.LocalPath)
		r.must(os.MkdirAll(filepath.Dir(to), 0o755), "整理照片")
		r.must(os.WriteFile(to, b, 0o600), "整理照片")
	}
	r.photos = dir
	return dir
}

// startSites 複製資料庫，再啟動 v6、v7，以及選用的已修正版本。
func (r *copyRun) startSites() {
	r.drop(dbOld)
	r.pg.query("postgres", "CREATE DATABASE "+dbNew+" TEMPLATE "+dbOld)
	if r.fixed != "" {
		r.pg.query("postgres", "CREATE DATABASE "+dbRef+" TEMPLATE "+dbOld)
	}
	r.injectFault()
	r.base = map[string]map[string]string{dbOld: r.pg.contents(dbOld), dbNew: r.pg.contents(dbNew)}
	r.old = r.startSite("app-v6", r.v6, dbOld, nil)
	r.new = r.startSite("app-v7", r.image, dbNew, nil)
	sites := []*site{r.old, r.new}
	if r.fixed != "" {
		r.ref = r.startSite("app-ref", r.fixed, dbRef, nil)
		sites = append(sites, r.ref)
	}
	for _, s := range sites {
		if !s.running() {
			r.check(false, "%s 啟動後自己停止了。%s", s.label, s.reason())
		}
		r.probe("container:" + s.name)
		s.ready()
	}
	r.report.pass("啟動", "v7 通過資料庫結構檢查並開始服務。兩個版本各用一份獨立的副本，都再次確認不能對外連線")
}

// reason 是 v7 停止前最後一筆錯誤。v7 的紀錄不含使用者的資料，v6 的不印。
func (s *site) reason() string {
	out := ""
	for line := range strings.Lines(s.logs()) {
		var entry struct {
			Level string `json:"level"`
			Err   string `json:"err"`
		}
		if json.Unmarshal([]byte(line), &entry) == nil && entry.Level == "ERROR" {
			out = entry.Err
		}
	}
	return out
}

// ready 等到需要登入的功能可以使用。
func (s *site) ready() {
	s.waitHealthy(2 * time.Minute)
	who := s.r.active()
	s.r.eventually(2*time.Minute, s.label+" 可以使用", func() bool {
		s.r.check(s.running(), "%s 自己停止了，可能是資料庫結構檢查沒有通過，或金鑰和資料庫不相符", s.label)
		resp, err := s.get("/api/accounts", who, "")
		return err == nil && resp.status == 200
	})
}

type reply struct {
	status int
	header http.Header
	body   []byte
}

// call 送出請求。身分由 headers 決定，網址與來源和正式環境相同。
func (s *site) call(method, path, contentType string, body io.Reader, headers map[string]string) (reply, error) {
	req, err := http.NewRequestWithContext(s.r.ctx, method, "http://"+s.ip+":3000"+path, body)
	if err != nil {
		return reply{}, err
	}
	home, err := url.Parse(s.r.origin)
	if err != nil {
		return reply{}, err
	}
	req.Host = home.Host
	req.Header.Set("Origin", s.r.origin)
	n := s.sent.Add(1) / 100 // 同一個來源 5 分鐘內有次數上限，每 100 個請求換一個
	req.Header.Set("X-Forwarded-For", fmt.Sprintf("10.%d.%d.%d", 1+n>>16&127, n>>8&255, n&255))
	req.Header.Set("X-Forwarded-Proto", cmp.Or(home.Scheme, "http"))
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	for name, value := range headers {
		if value == "" {
			req.Header.Del(name)
			continue
		}
		req.Header.Set(name, value)
	}
	resp, err := client.Do(req)
	if err != nil {
		return reply{}, err
	}
	defer func() { _ = resp.Body.Close() }()
	b, err := io.ReadAll(resp.Body)
	return reply{resp.StatusCode, resp.Header, b}, err
}

// get 以某位使用者的身分讀取，ledger 是空字串時是個人帳本。
func (s *site) get(path string, p *person, ledger string) (reply, error) {
	headers := map[string]string{"Cookie": "authToken=" + p.session}
	if ledger != "" {
		headers["X-Ledger-Id"] = ledger
	}
	return s.call("GET", path, "", nil, headers)
}

// send 以某位使用者的身分送出 JSON。
func (s *site) send(method, path string, p *person, body []byte) (reply, error) {
	return s.call(method, path, "application/json", bytes.NewReader(body), map[string]string{"Cookie": "authToken=" + p.session})
}

func (s *site) mustSend(method, path string, p *person, want int, body []byte) []byte {
	resp, err := s.send(method, path, p, body)
	s.r.must(err, s.label+" "+method+" 失敗")
	s.r.check(resp.status == want, "%s 的 %s %s 得到 %d，應為 %d", s.label, method, strings.SplitN(path, "?", 2)[0], resp.status, want)
	return resp.body
}
