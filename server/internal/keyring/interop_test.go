package keyring

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type nodeJob struct {
	Fresh    bool               `json:"fresh"`
	Secrets  map[Purpose]string `json:"secrets"`
	Previous string             `json:"previous"`
	Pending  string             `json:"pending"`
}

type nodeKey struct {
	KID  string `json:"kid"`
	Hash string `json:"hash"`
}

type nodeResult struct {
	Enabled  bool                  `json:"enabled"`
	Active   map[Purpose]*nodeKey  `json:"active"`
	Legacy   map[Purpose][]nodeKey `json:"legacy"`
	Secrets  map[Purpose]string    `json:"secrets"`
	Previous nodeKey               `json:"previous"`
	Pending  nodeKey               `json:"pending"`
}

// node 對同一個資料庫執行 Node 版的金鑰環。
func node(t *testing.T, s *store.Store, env vars, job nodeJob) nodeResult {
	t.Helper()
	in, err := json.Marshal(job)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import",
		"./tests/setup/register.mjs", "server/testdata/verify-go-keyring.mjs")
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
	noSecrets(t, env, stderr.String())
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	var result nodeResult
	lines := bytes.Split(bytes.TrimSpace(out), []byte("\n"))
	if err := json.Unmarshal(lines[len(lines)-1], &result); err != nil || !result.Enabled {
		t.Fatalf("Node 沒有啟用金鑰環：%v", err)
	}
	return result
}

func mark(k Key) nodeKey {
	sum := sha256.Sum256(k.Secret)
	return nodeKey{KID: k.KID, Hash: hex.EncodeToString(sum[:])}
}

// same 比對兩邊讀到的每一把金鑰，並互相解開對方加密的內容。
func same(t *testing.T, d *DB, got nodeResult) {
	t.Helper()
	for _, p := range Purposes {
		key := active(t, d, p)
		if got.Active[p] == nil || *got.Active[p] != mark(key) {
			t.Errorf("%s 使用中的金鑰不同", p)
		}
		legacy, err := d.Legacy(t.Context(), p)
		if err != nil || len(legacy) != len(got.Legacy[p]) {
			t.Fatalf("%s 相容金鑰數量不同：%d %d %v", p, len(legacy), len(got.Legacy[p]), err)
		}
		seen := map[nodeKey]bool{}
		for _, k := range legacy {
			seen[mark(k)] = true
		}
		for _, k := range got.Legacy[p] {
			if !seen[k] {
				t.Errorf("%s 相容金鑰不同", p)
			}
		}
		if text, err := DecryptVersionedSecret(got.Secrets[p], key.Secret, p, key.KID); err != nil || text != "Node 寫入 🙂" {
			t.Errorf("解不開 Node 加密的 %s 內容：%v", p, err)
		}
	}
}

func goSecrets(t *testing.T, d *DB) map[Purpose]string {
	t.Helper()
	out := map[Purpose]string{}
	for _, p := range Purposes {
		key := active(t, d, p)
		var err error
		if out[p], err = EncryptVersionedSecret("Go 寫入 🙂", key.Secret, p, key.KID); err != nil {
			t.Fatal(err)
		}
	}
	return out
}

func TestNodeInterop(t *testing.T) {
	photos := func() vars {
		return newVars().with(vars{"PHOTO_MASTER_KEY": b64(randomKey()), "PHOTO_MASTER_KEY_OLD": b64(randomKey())})
	}
	t.Run("Node 建立，Go 讀取", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), photos()
		result := node(t, s, env, nodeJob{})
		same(t, start(t, s, vars{"KEYRING_ROOT_KEK": env["KEYRING_ROOT_KEK"]}), result)
		if n := count(t, s, "true"); n != 4 {
			t.Fatalf("Go 啟動後金鑰變成 %d 把", n)
		}
	})
	t.Run("Go 建立並輪替到一半，Node 讀取", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), photos()
		d := start(t, s, env)
		first := active(t, d, PurposeJWT)
		testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'previous' WHERE purpose = 'jwt'")
		add(t, s, env, PurposeJWT, testKID, "active", randomKey())
		add(t, s, env, PurposeJWT, otherKID, "pending", randomKey())
		pending, err := d.Pending(t.Context(), PurposeJWT, otherKID)
		if err != nil {
			t.Fatal(err)
		}
		result := node(t, s, env, nodeJob{Secrets: goSecrets(t, d), Previous: first.KID, Pending: otherKID})
		same(t, d, result)
		if result.Previous != mark(first) || result.Pending != mark(pending) {
			t.Fatal("前一把或輪替中的金鑰不同")
		}
		if n := count(t, s, "true"); n != 6 {
			t.Fatalf("Node 啟動後金鑰變成 %d 把", n)
		}
	})
	t.Run("搬遷匯入的新金鑰環", func(t *testing.T) {
		t.Parallel()
		s, env := testdb.New(t), newVars()
		d := start(t, s, env)
		if _, err := d.CreateFreshKeyring(t.Context(), nil); err != nil {
			t.Fatal(err)
		}
		same(t, d, node(t, s, env, nodeJob{Secrets: goSecrets(t, d)}))
		same(t, d, node(t, s, env, nodeJob{Fresh: true})) // 同一個 Go 程序要立刻讀到 Node 換掉的金鑰
	})
	t.Run("OpenBao：Node 建立，Go 讀取", func(t *testing.T) {
		t.Parallel()
		s, bao := testdb.New(t), newBao(t)
		env := bao.vars().with(vars{"PHOTO_MASTER_KEY": b64(randomKey())})
		result := node(t, s, env, nodeJob{})
		same(t, start(t, s, env), result)
		if got := bao.seen(); got != "transit/datakey/plaintext transit/decrypt" {
			t.Fatalf("OpenBao 請求為 %q", got)
		}
	})
	t.Run("OpenBao：Go 建立，Node 讀取", func(t *testing.T) {
		t.Parallel()
		s, bao := testdb.New(t), newBao(t)
		env := bao.vars().with(vars{"PHOTO_MASTER_KEY": b64(randomKey())})
		d := start(t, s, env)
		same(t, d, node(t, s, env, nodeJob{Secrets: goSecrets(t, d)}))
		if got := bao.seen(); got != "transit/datakey/plaintext transit/decrypt" {
			t.Fatalf("OpenBao 請求為 %q", got)
		}
	})
}
