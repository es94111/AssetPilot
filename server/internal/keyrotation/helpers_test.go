package keyrotation

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json/v2"
	"fmt"
	"log/slog"
	"maps"
	"net/http"
	"os/exec"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

type vars map[string]string

func random() string {
	var b [32]byte
	rand.Read(b[:])
	return base64.StdEncoding.EncodeToString(b[:])
}

func newVars() vars {
	return vars{
		"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": random(), "JWT_SECRET": "jwt-" + random(),
		"API_TOKEN_ENCRYPTION_KEY": random(), "PHOTO_MASTER_KEY": random(), "PHOTO_MASTER_KEY_OLD": random(),
	}
}

var began = time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)

// replica 是一個獨立的執行個體：共用資料庫，金鑰快取與識別碼各自獨立，時間由測試撥動。
type replica struct {
	*Service
	t    *testing.T
	ring *hooked
	now  atomic.Int64
}

// hooked 在讀取金鑰之前先執行 before，用來在固定的位置插入其他動作。
type hooked struct {
	*keyring.DB
	before func(kid string)
}

func (h *hooked) ByID(ctx context.Context, p keyring.Purpose, kid string) (keyring.Key, error) {
	if h.before != nil {
		h.before(kid)
	}
	return h.DB.ByID(ctx, p, kid)
}

func start(t *testing.T, s *store.Store, env vars) *replica {
	t.Helper()
	r := &replica{t: t}
	r.now.Store(began.UnixMilli())
	now := func() time.Time { return time.UnixMilli(r.now.Load()).UTC() }
	e, log := config.FromMap(maps.Clone(env)), slog.New(slog.DiscardHandler)
	group := tasks.New(log)
	t.Cleanup(func() { _ = group.Close(context.Background()) })
	db := keyring.NewDB(keyring.Options{Store: s, Env: e, Now: now, HTTP: &http.Client{}, Log: log})
	if on, err := db.Initialize(t.Context()); err != nil || !on {
		t.Fatalf("金鑰環沒有啟用：%v %v", on, err)
	}
	r.ring = &hooked{DB: db}
	r.Service = New(&core.Deps{
		Env: e, Store: s, Log: log, Now: now, HTTP: &http.Client{}, Keys: r.ring, Tasks: group,
		Audit: audit.New(audit.Options{Store: s, Env: e, Now: now, Log: log}),
	})
	return r
}

func (r *replica) pass(d time.Duration) { r.now.Add(d.Milliseconds()) }

// must 讓測試在第一個錯誤停下來。
func must[T any](v T, err error) func(testing.TB) T {
	return func(t testing.TB) T {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
		return v
	}
}

func ok(t testing.TB, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func wantCode(t testing.TB, err error, code string) {
	t.Helper()
	if !hasCode(err, code) {
		t.Errorf("得到 %v，應為 %s", err, code)
	}
}

// data 是使用者的加密資料，內容由測試記住，任何時候都要讀得回來。
type data struct {
	webhooks map[string]string // 識別碼 → 密鑰
	photos   map[string]string // 使用者 → 照片內容
	files    map[string][]byte // 使用者 → 加密後的照片
}

func addWebhook(t testing.TB, s *store.Store, id, secret, payload string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, secret_prefix, events, active, created_at, updated_at)
		VALUES ($1, 'u1', 'https://hook.example.test', $2, $3, '', 1, 1, 1)`, id, payload, secret[:12])
}

// fill 準備 n 個 Webhook 和 n 個人的照片，混合三種格式：啟用金鑰環之前的舊格式（主金鑰與更早的主金鑰），
// 以及金鑰環的格式。
func (r *replica) fill(n int) *data {
	r.t.Helper()
	t, s, env := r.t, r.d.Store, r.d.Env
	out := &data{map[string]string{}, map[string]string{}, map[string][]byte{}}
	for i := range n {
		id := fmt.Sprintf("w%04d", i)
		secret := "whsec_" + rand.Text() + id
		payload := ""
		if i%2 == 0 {
			payload = must(keyring.EncryptSecret(secret, env.Get("API_TOKEN_ENCRYPTION_KEY")))(t)
		} else {
			payload = must(webhooks.EncryptSecret(t.Context(), r.d, secret))(t)
		}
		addWebhook(t, s, id, secret, payload)
		out.webhooks[id] = secret

		user, text := fmt.Sprintf("p%04d", i), "照片 "+rand.Text()
		out.photos[user] = text
		if i%3 == 2 {
			out.files[user] = must(attachments.From(r.d).EncryptPhoto(t.Context(), user, []byte(text)))(t)
			continue
		}
		master := must(base64.StdEncoding.DecodeString(env.Get([]string{"PHOTO_MASTER_KEY", "PHOTO_MASTER_KEY_OLD"}[i%3])))(t)
		dek := keyring.NewDEK()
		w := must(keyring.WrapDEK(master, dek))(t)
		testdb.Exec(t, s, "INSERT INTO user_photo_keys (user_id, wrapped_dek, iv, tag, key_id, created_at) VALUES ($1, $2, $3, $4, '', 1)", user, w.Wrapped, w.IV, w.Tag)
		out.files[user] = must(keyring.EncryptPhoto(dek, []byte(text)))(t)
	}
	return out
}

// readable 用正式的讀取程式，確認每一筆都解得開而且內容沒有變。
func (r *replica) readable(want *data) {
	r.t.Helper()
	t := r.t
	rows, err := r.d.Store.Pool.Query(t.Context(), "SELECT id, secret_encrypted FROM webhook_subscriptions")
	ok(t, err)
	stored := map[string]string{}
	var id, payload string
	_, err = pgx.ForEachRow(rows, []any{&id, &payload}, func() error { stored[id] = payload; return nil })
	ok(t, err)
	got := map[string]string{}
	for id, payload := range stored {
		if got[id], err = webhooks.DecryptSecret(t.Context(), r.d, payload); err != nil {
			t.Errorf("Webhook %s 讀不到了：%v", id, err)
		}
	}
	if !maps.Equal(got, want.webhooks) {
		t.Error("Webhook 密鑰的內容改變了")
	}
	photos := attachments.From(r.d)
	for user, file := range want.files {
		if text, err := photos.DecryptPhoto(t.Context(), user, file); err != nil || string(text) != want.photos[user] {
			t.Errorf("%s 的照片讀不到了：%v", user, err)
		}
	}
}

// begun 建立並啟用一次輪替，還沒有重新加密任何資料。
func (r *replica) begun(p keyring.Purpose) string {
	r.t.Helper()
	id := must(r.Prepare(r.t.Context(), p))(r.t)
	ok(r.t, r.Activate(r.t.Context(), id, true))
	return id
}

func (r *replica) job(id string) dbq.KeyringRotation {
	r.t.Helper()
	return must(r.pool().RotationJob(r.t.Context(), id))(r.t)
}

func (r *replica) schedule(p keyring.Purpose) dbq.KeyringRotationSchedule {
	r.t.Helper()
	return must(r.pool().RotationSchedule(r.t.Context(), string(p)))(r.t)
}

// edit 改寫送出的 SQL，讓對照組拿掉保護條件，正式程式不必另開參數。
type edit struct {
	dbq.DBTX
	old, new string
	used     *atomic.Int64
}

func (e edit) Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error) {
	if strings.Contains(sql, e.old) {
		e.used.Add(1)
		sql = strings.Replace(sql, e.old, e.new, 1)
	}
	return e.DBTX.Exec(ctx, sql, args...)
}

func (e edit) QueryRow(ctx context.Context, sql string, args ...any) pgx.Row {
	if strings.Contains(sql, e.old) {
		e.used.Add(1)
		sql = strings.Replace(sql, e.old, e.new, 1)
	}
	return e.DBTX.QueryRow(ctx, sql, args...)
}

// without 拿掉 SQL 裡的 text，測試結束時確認真的有用到。
func (r *replica) without(text, replacement string) {
	var used atomic.Int64
	r.queries = func(db dbq.DBTX) *dbq.Queries { return dbq.New(edit{db, text, replacement, &used}) }
	r.t.Cleanup(func() {
		if used.Load() == 0 {
			r.t.Errorf("SQL 裡沒有 %q，對照組沒有作用", text)
		}
	})
}

type step map[string]any

// node 讓現行的 Node 程式操作同一個資料庫，回傳每一步的結果。
func node(t *testing.T, s *store.Store, env vars, steps ...step) []json2 {
	t.Helper()
	in := must(json.Marshal(steps))(t)
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import",
		"./tests/setup/register.mjs", "server/testdata/keyrotation-node.mjs")
	cmd.Dir = "../../.." // Node 從目前資料夾尋找 lib/pgSyncWorker.cjs，找錯會一直等待而不報錯
	cmd.Stdin = bytes.NewReader(in)
	cmd.Env = []string{"NODE_ENV=test", "TZ=UTC", "NODE_NO_WARNINGS=1", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env")}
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
	var results []json2
	if err := json.Unmarshal(lines[len(lines)-1], &results); err != nil {
		t.Fatalf("看不懂 Node 的輸出：%v\n%s", err, stderr.String())
	}
	return results
}

// json2 是還沒解析的一段結果。
type json2 []byte

func (j *json2) UnmarshalJSON(b []byte) error { *j = bytes.Clone(b); return nil }

func into[T any](t *testing.T, raw json2) T {
	t.Helper()
	var v T
	ok(t, json.Unmarshal(raw, &v))
	return v
}

func started(r *replica, id string) dbq.RotationScheduleStartedParams {
	job := r.job(id)
	return dbq.RotationScheduleStartedParams{RotationID: id, StartedAt: job.CreatedAt, Now: r.d.NowMS(), Purpose: job.Purpose}
}

func jsonBytes(v any) ([]byte, error) { return json.Marshal(v) }
