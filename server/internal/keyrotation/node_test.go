package keyrotation

import (
	"encoding/base64"
	"maps"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type nodeProgress struct {
	ID          string `json:"id"`
	Status      string `json:"status"`
	Scanned     int64  `json:"scanned"`
	Reencrypted int64  `json:"reencrypted"`
}

type nodeRead struct {
	Webhooks map[string]string `json:"webhooks"`
	Photos   map[string]string `json:"photos"`
}

func encoded(files map[string][]byte) map[string]string {
	out := map[string]string{}
	for user, file := range files {
		out[user] = base64.StdEncoding.EncodeToString(file)
	}
	return out
}

// same 確認 Node 讀到的每一筆都和原文相同。
func same(t *testing.T, raw json2, want *data) {
	t.Helper()
	got := into[nodeRead](t, raw)
	if !maps.Equal(got.Webhooks, want.webhooks) || !maps.Equal(got.Photos, want.photos) {
		t.Error("Node 讀到的內容和原文不同")
	}
}

// live 讓 Go 使用真實時間，和 Node 共用同一個資料庫時兩邊的時間才接得上。
func live(t *testing.T, s *store.Store, env vars) *replica {
	t.Helper()
	r := start(t, s, env)
	r.now.Store(time.Now().UnixMilli())
	return r
}

// Node 加密的由 Go 輪替，Go 加密的由 Node 輪替，兩邊都要讀得到。
func TestEitherSideRotatesTheOthersData(t *testing.T) {
	t.Run("Node 寫入，Go 輪替，Node 讀取", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), newVars()
		testdb.User(t, s, "u1")
		want := &data{map[string]string{"n1": "whsec_node-one-secret", "n2": "whsec_node-two-secret"}, map[string]string{"p1": "一", "p2": "二"}, map[string][]byte{}}
		wrote := node(t, s, env, step{"do": "write", "webhooks": want.webhooks, "photos": want.photos})
		for user, file := range into[map[string]string](t, wrote[0]) {
			want.files[user] = must(base64.StdEncoding.DecodeString(file))(t)
		}
		r := live(t, s, env)
		r.readable(want)
		for _, p := range keyring.Purposes {
			if got := must(r.Run(t.Context(), r.begun(p), nil, nil))(t); got.Status != completed {
				t.Errorf("%s 得到 %+v", p, got)
			}
		}
		r.readable(want)
		same(t, node(t, s, env, step{"do": "read", "files": encoded(want.files)})[0], want)
	})
	t.Run("Go 寫入，Node 輪替，Go 讀取", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), newVars()
		r := live(t, s, env)
		want := r.fill(30)
		for _, p := range []keyring.Purpose{keyring.PurposeAPIToken, keyring.PurposePhoto} {
			id := into[string](t, node(t, s, env, step{"do": "prepare", "purpose": p})[0])
			out := node(t, s, env, step{"do": "activate", "id": id}, step{"do": "run", "id": id}, step{"do": "read", "files": encoded(want.files)})
			if got := into[nodeProgress](t, out[1]); got.Status != completed || got.Reencrypted != 30 {
				t.Errorf("%s 得到 %+v", p, got)
			}
			same(t, out[2], want)
			r.readable(want)
		}
	})
}

// 一邊準備、啟用、做到一半就突然結束，另一邊接著做完，再由原來那邊回復。
func TestEitherSideContinues(t *testing.T) {
	const p = keyring.PurposePhoto
	t.Run("Node 做到一半，Go 接續", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), newVars()
		r := live(t, s, env)
		want := r.fill(230)
		id := into[string](t, node(t, s, env, step{"do": "prepare", "purpose": p})[0])
		out := node(t, s, env, step{"do": "activate", "id": id}, step{"do": "run", "id": id, "die": 1})
		if got := into[nodeProgress](t, out[1]); got.Status != running || got.Scanned != 100 {
			t.Fatalf("Node 停在 %+v", got)
		}
		r.readable(want)
		r.enable(p, 1)
		ok(t, r.Tick(t.Context())) // 由排程接手
		if job := r.job(id); job.Status != completed || job.ScannedCount != 230 || job.ReencryptedCount != 230 {
			t.Errorf("Go 接續後得到 %+v", job)
		}
		r.readable(want)
		out = node(t, s, env, step{"do": "rollback", "id": id}, step{"do": "read", "files": encoded(want.files)})
		same(t, out[1], want)
		r.readable(want)
	})
	t.Run("Go 做到一半，Node 接續", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), newVars()
		r := live(t, s, env)
		want := r.fill(230)
		r.enable(p, 1)
		id := r.begun(p)
		if more := must(r.batch(t.Context(), id))(t); !more {
			t.Fatal("第一批做完還有後面的")
		}
		out := node(t, s, env, step{"do": "tick"}, step{"do": "progress", "id": id}, step{"do": "read", "files": encoded(want.files)})
		if got := into[nodeProgress](t, out[1]); got.Status != completed || got.Scanned != 230 || got.Reencrypted != 230 {
			t.Errorf("Node 接續後得到 %+v", got)
		}
		same(t, out[2], want)
		r.readable(want)
		if row := r.schedule(p); row.LastRotationID != id || row.LastCompletedAt == 0 {
			t.Errorf("Node 更新的排程 %+v", row)
		}
		ok(t, r.Rollback(t.Context(), id))
		r.readable(want)
	})
}

// 由 Node 執行輪替時，靠 Go 的心跳知道 Go 也在使用金鑰，Go 還沒回報之前不能啟用。
// 過渡期輪替留給 Node 時照常進行；已經交給 Go 的話，後面那個 Node 不會回報，Go 要替它擋下來。
func TestNodeWaitsForGo(t *testing.T) {
	const p = keyring.PurposePhoto
	const legacy = "http://127.0.0.1:3001"
	for _, c := range []struct{ name, legacy, jobs, status string }{
		{"後面沒有 Node", "", "", completed}, {"過渡期由 Node 執行輪替", legacy, "", completed}, {"過渡期已經交給 Go", legacy, "push, keyring", prepared},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			s, env := testdb.New(t), newVars()
			front := maps.Clone(env)
			front["LEGACY_URL"], front["ASSETPILOT_GO_JOBS"] = c.legacy, c.jobs
			r := live(t, s, front)
			want := r.fill(6)
			ok(t, r.Heartbeat(t.Context())) // 輪替還沒開始，只有心跳
			r.enable(p, 1)
			if got := into[string](t, node(t, s, env, step{"do": "tick"})[0]); got != prepared {
				t.Fatalf("Go 還沒回報，Node 就得到 %s", got)
			}
			// 上一個 Node 已經結束，它的心跳兩分鐘後才會過期，這裡直接移除。
			testdb.Exec(t, s, "DELETE FROM keyring_rotation_instances WHERE instance_id <> $1", r.instance().id)
			ok(t, r.Heartbeat(t.Context()))
			if got := into[string](t, node(t, s, env, step{"do": "tick"})[0]); got != c.status {
				t.Errorf("Node 得到 %s，應為 %s", got, c.status)
			}
			r.readable(want)
		})
	}
}

// 後台看到的狀態，同一個資料庫兩邊逐位元組相同。
func TestStatusMatchesNode(t *testing.T) {
	s, env := testdb.New(t), newVars()
	r := live(t, s, env)
	r.fill(3)
	_ = must(r.Run(t.Context(), r.begun(keyring.PurposeAPIToken), nil, nil))(t)
	r.pass(time.Second)
	_ = must(r.Prepare(t.Context(), keyring.PurposePhoto))(t)
	ok(t, r.Heartbeat(t.Context()))
	ok(t, r.setPaused(t.Context(), "jwt", true, "admin"))
	ok(t, r.saveSettings(t.Context(), settingsInput{2, true, []scheduleInput{{"photo", true, 30}, {"jwt", false, 90}, {"api-token", true, 365}}}, "admin"))
	want := node(t, s, env, step{"do": "status"})[0]
	got := must(jsonBytes(must(r.Status(t.Context()))(t)))(t)
	if string(got) != string(want) {
		t.Errorf("Go   %s\nNode %s", got, want)
	}
}
