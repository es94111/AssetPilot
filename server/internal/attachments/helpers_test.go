package attachments

import (
	"bytes"
	"cmp"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json/v2"
	"image"
	"image/png"
	"io"
	"log/slog"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type vars map[string]string

func masterKey() string {
	b := make([]byte, 32)
	rand.Read(b)
	return base64.StdEncoding.EncodeToString(b)
}

// people 是登入與帳本的替身，Cookie 的值就是資料擁有者。
type people struct{}

func (people) Authenticate(r *http.Request) (auth.Identity, error) {
	id := httpapi.CookieValue(r.Header, "authToken")
	if id == "" {
		return auth.Identity{}, httpapi.Reject(401, "未登入")
	}
	return auth.Identity{OwnerID: id, ActorID: id, IsAdmin: id == "admin"}, nil
}
func (people) CheckAdmin(*http.Request, auth.Identity, bool) error               { return nil }
func (people) IsDataPath(string) bool                                            { return true }
func (people) PersonalJobs(*http.Request, auth.Identity) (bool, error)           { return false, nil }
func (people) Audit(context.Context, *http.Request, auth.Identity, string) error { return nil }
func (people) Resolve(_ *http.Request, id auth.Identity, _ bool) (auth.Identity, error) {
	id.Ledger = &auth.LedgerAccess{ID: "book", Role: auth.RoleOwner}
	return id, nil
}

// bucket 是放在記憶體的 S3。before 不是 nil 時先執行，可以在寫入途中插入其他動作。
type bucket struct {
	mu      sync.Mutex
	objects map[string][]byte
	before  func(r *http.Request) error
}

func (*bucket) SimulatesNetwork() {}

func (b *bucket) RoundTrip(r *http.Request) (*http.Response, error) {
	if b.before != nil {
		if err := b.before(r); err != nil {
			return nil, err
		}
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	key := strings.TrimPrefix(r.URL.Path, "/photos/")
	body, found := b.objects[key]
	status := http.StatusOK
	switch {
	case r.Method == http.MethodPut:
		b.objects[key], _ = io.ReadAll(r.Body)
		body = nil
	case !found:
		status = http.StatusNotFound
	case r.Method == http.MethodDelete:
		delete(b.objects, key)
		body = nil
	}
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(bytes.NewReader(body)), ContentLength: int64(len(body))}, nil
}

type site struct {
	*core.Deps
	t      *testing.T
	bucket *bucket
	dir    string
	log    *bytes.Buffer
	h      http.Handler
}

// setup 建立使用者 u1、u2，以及 u1 的交易 tx。
func setup(t *testing.T, s *store.Store, env vars) *site {
	t.Helper()
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	transaction(t, s, "tx")
	all := vars{"TRANSACTION_PHOTO_LOCAL_DIR": filepath.Join(t.TempDir(), "photos"), "MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "secret", "MEGA_S4_BUCKET": "photos"}
	for name, v := range env {
		all[name] = v
	}
	st := &site{t: t, bucket: &bucket{objects: map[string][]byte{}}, dir: all["TRANSACTION_PHOTO_LOCAL_DIR"], log: new(bytes.Buffer)}
	log := slog.New(slog.NewTextHandler(&lockedWriter{w: st.log}, nil))
	e := config.FromMap(all)
	st.Deps = &core.Deps{
		Env: e, Store: s, Log: log, Now: time.Now, HTTP: &http.Client{Transport: st.bucket}, Keys: keyring.Static{},
		Access:   &access.Guard{Auth: people{}, Ledgers: people{}},
		Audit:    audit.New(audit.Options{Store: s, Env: e, Now: time.Now, Log: log}),
		ClientIP: func(*http.Request) string { return "192.0.2.1" },
	}
	rt := httpapi.NewRouter("transactions", http.NotFoundHandler())
	rt.Log = log
	Register(rt, st.Deps)
	st.h = rt
	return st
}

type lockedWriter struct {
	mu sync.Mutex
	w  io.Writer
}

func (l *lockedWriter) Write(b []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.w.Write(b)
}

func transaction(t *testing.T, s *store.Store, id string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, date, created_at, updated_at) VALUES ($1, 'u1', 'expense', 1, '2026-12-23', 1, 1)`, id)
}

func (st *site) service() *Service { return From(st.Deps) }

func (st *site) count(sql string, args ...any) int {
	st.t.Helper()
	return testdb.One[int](st.t, st.Store, "SELECT count(*) FROM "+sql, args...)
}

// files 列出照片資料夾裡的所有檔案，路徑相對於根目錄。
func (st *site) files() []string {
	st.t.Helper()
	out := []string{}
	err := filepath.WalkDir(st.dir, walkFiles(st.dir, &out))
	if err != nil {
		st.t.Fatal(err)
	}
	return out
}

type photo struct{ field, name, mimeType, body string }

// png1x1 只有 PNG 的開頭，足以通過格式辨識，後面可以接任意內容讓每張不同。
const png1x1 = "\x89PNG\r\n\x1a\n"

func form(photos ...photo) (contentType string, body []byte) {
	var b bytes.Buffer
	w := multipart.NewWriter(&b)
	for _, p := range photos {
		h := textproto.MIMEHeader{}
		h.Set("Content-Disposition", `form-data; name="`+cmp.Or(p.field, "photos")+`"; filename="`+p.name+`"`)
		h.Set("Content-Type", cmp.Or(p.mimeType, "image/png"))
		part, _ := w.CreatePart(h)
		_, _ = part.Write([]byte(p.body))
	}
	_ = w.Close()
	return w.FormDataContentType(), b.Bytes()
}

func request(method, user, path, contentType string, body []byte) *http.Request {
	r := httptest.NewRequest(method, "/api/transactions/"+path, bytes.NewReader(body))
	if user != "" {
		r.Header.Set("Cookie", "authToken="+user)
	}
	if contentType != "" {
		r.Header.Set("Content-Type", contentType)
	}
	r.Header.Set("User-Agent", "test-agent")
	return r
}

func (st *site) do(method, user, path, contentType string, body []byte) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	st.h.ServeHTTP(w, request(method, user, path, contentType, body))
	return w
}

func (st *site) upload(photos ...photo) *httptest.ResponseRecorder {
	contentType, body := form(photos...)
	return st.do("POST", "u1", "tx/attachments", contentType, body)
}

func decode[T any](t *testing.T, b []byte) (v T) {
	t.Helper()
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatalf("%v：%s", err, b)
	}
	return v
}

type nodeSave struct {
	User     string `json:"user"`
	Tx       string `json:"tx"`
	Filename string `json:"filename"`
	Body     []byte `json:"body"`
}

type nodeJob struct {
	Read     []string   `json:"read"`
	Save     []nodeSave `json:"save"`
	Compress bool       `json:"compress"`
}

type nodePhoto struct {
	Name     string `json:"name"`
	Before   []byte `json:"before"`
	After    []byte `json:"after"`
	MimeType string `json:"mimeType"`
	ByteSize int64  `json:"byteSize"`
}

type nodeResult struct {
	Read   [][]byte    `json:"read"`
	Saved  []Row       `json:"saved"`
	Photos []nodePhoto `json:"photos"`
	Result Compressed  `json:"result"`
}

// node 對同一個資料庫與照片資料夾執行現行的 Node 程式。
func node(t *testing.T, st *site, env vars, job nodeJob) nodeResult {
	t.Helper()
	in, err := json.Marshal(job)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 90*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import",
		"./tests/setup/register.mjs", "server/testdata/verify-go-attachments.mjs")
	cmd.Dir = "../../.." // Node 從目前資料夾尋找 lib/pgSyncWorker.cjs
	cmd.Stdin = bytes.NewReader(in)
	cmd.Env = []string{"NODE_ENV=test", "TZ=UTC", "NODE_NO_WARNINGS=1", "DATABASE_URL=" + st.Store.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "TRANSACTION_PHOTO_LOCAL_DIR=" + st.dir,
		"MEGA_S4_ACCESS_KEY_ID=id", "MEGA_S4_SECRET_ACCESS_KEY=secret", "MEGA_S4_BUCKET=photos"}
	for name, v := range env {
		cmd.Env = append(cmd.Env, name+"="+v)
	}
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	lines := bytes.Split(bytes.TrimSpace(out), []byte("\n"))
	return decode[nodeResult](t, lines[len(lines)-1])
}

// pngPhoto 是壓縮後一定會變小的 PNG。
func pngPhoto(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 200, 200))
	for i := range img.Pix {
		img.Pix[i] = byte(i%7*9 + i/800)
	}
	var b bytes.Buffer
	if err := (&png.Encoder{CompressionLevel: png.NoCompression}).Encode(&b, img); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}
