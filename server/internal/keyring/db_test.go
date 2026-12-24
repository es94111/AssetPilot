package keyring

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"maps"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const testNow = 1_766_376_000_000

type vars map[string]string

func (v vars) with(more vars) vars {
	out := maps.Clone(v)
	maps.Copy(out, more)
	return out
}

func newVars() vars {
	return vars{
		"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": b64(randomKey()),
		"JWT_SECRET": " jwt-" + b64(randomKey()) + " ", "API_TOKEN_ENCRYPTION_KEY": "api-" + b64(randomKey()),
	}
}

// process 模擬一個獨立的程序：共用資料庫，記憶體各自獨立。
func process(s *store.Store, env vars) *DB {
	return NewDB(Options{
		Store: s, Env: config.FromMap(env), Log: slog.New(slog.DiscardHandler),
		Now: func() time.Time { return time.UnixMilli(testNow) }, HTTP: &http.Client{},
	})
}

func start(t *testing.T, s *store.Store, env vars) *DB {
	t.Helper()
	d := process(s, env)
	if on, err := d.Initialize(t.Context()); err != nil || !on {
		t.Fatalf("初始化失敗：%v %v", on, err)
	}
	return d
}

// refuse 確認啟動被拒絕、錯誤不含任何設定值，而且沒有新增金鑰。
func refuse(t *testing.T, s *store.Store, env vars, want string) {
	t.Helper()
	before := count(t, s, "true")
	on, err := process(s, env).Initialize(t.Context())
	var config ConfigurationError
	if on || !errors.As(err, &config) || !strings.Contains(err.Error(), want) {
		t.Fatalf("應停止啟動並說明 %q，得到 %v %v", want, on, err)
	}
	noSecrets(t, env, err.Error())
	if n := count(t, s, "true"); n != before {
		t.Fatalf("停止啟動時不可新增金鑰，%d 變成 %d", before, n)
	}
}

func noSecrets(t *testing.T, env vars, text string) {
	t.Helper()
	for name, v := range env {
		if v = strings.TrimSpace(v); len(v) > 12 && !strings.HasPrefix(v, "http") && strings.Contains(text, v) {
			t.Errorf("文字中出現 %s 的內容", name)
		}
	}
}

func count(t *testing.T, s *store.Store, where string) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM keyring_keys WHERE "+where)
}

func active(t *testing.T, d *DB, p Purpose) Key {
	t.Helper()
	key, ok, err := d.Active(t.Context(), p)
	if err != nil || !ok {
		t.Fatalf("讀不到 %s 金鑰：%v %v", p, ok, err)
	}
	return key
}

// add 直接寫入一把指定狀態的金鑰，模擬另一個程序的輪替。
func add(t *testing.T, s *store.Store, env vars, p Purpose, kid, status string, secret []byte) {
	t.Helper()
	root, err := ParseRootKEK(env["KEYRING_ROOT_KEK"])
	if err != nil {
		t.Fatal(err)
	}
	w, err := WrapPurposeKey(secret, root, string(p), kid)
	if err != nil {
		t.Fatal(err)
	}
	testdb.Exec(t, s, `INSERT INTO keyring_keys (kid, purpose, wrapped_key, wrap_iv, wrap_tag, status, created_at)
		VALUES ($1, $2, $3, $4, $5, $6, 1)`, kid, p, w.Ciphertext, w.IV, w.Tag, status)
}

func TestInitialize(t *testing.T) {
	t.Run("第一次啟用收進環境變數的金鑰", func(t *testing.T) {
		s, env := testdb.New(t), newVars()
		photo, old := randomKey(), randomKey()
		env = env.with(vars{"PHOTO_MASTER_KEY": b64(photo), "PHOTO_MASTER_KEY_OLD": b64(old)})
		d := start(t, s, env)
		for p, want := range map[Purpose][]byte{
			PurposeJWT: []byte(strings.TrimSpace(env["JWT_SECRET"])), PurposeAPIToken: []byte(env["API_TOKEN_ENCRYPTION_KEY"]), PurposePhoto: photo,
		} {
			key := active(t, d, p)
			if !bytes.Equal(key.Secret, want) || !keyID.MatchString(key.KID) || len(key.KID) != 18 {
				t.Errorf("%s 金鑰或識別碼不符", p)
			}
		}
		legacy, err := d.Legacy(t.Context(), PurposePhoto)
		if err != nil || len(legacy) != 2 {
			t.Fatalf("照片應有兩把相容金鑰：%d %v", len(legacy), err)
		}
		if !bytes.Equal(legacy[0].Secret, old) && !bytes.Equal(legacy[1].Secret, old) {
			t.Error("沒有收進前一把照片金鑰")
		}
		if n := count(t, s, "accept_legacy = 1 AND created_at = 1766376000000"); n != 4 {
			t.Errorf("應有 4 把相容金鑰，得到 %d", n)
		}
		if at := testdb.One[int64](t, s, "SELECT updated_at FROM keyring_control"); at != testNow {
			t.Errorf("啟用時間為 %d", at)
		}
		// 重新啟動時環境變數已移除，仍以資料庫為準。
		again := start(t, s, vars{"KEYRING_ROOT_KEK": env["KEYRING_ROOT_KEK"]})
		if !bytes.Equal(active(t, again, PurposePhoto).Secret, photo) || count(t, s, "true") != 4 {
			t.Error("重新啟動後金鑰改變")
		}
	})
	t.Run("只設定 root KEK 時先備妥金鑰，不啟用", func(t *testing.T) {
		s, env := testdb.New(t), newVars()
		env = env.with(vars{"KEYRING_ENABLE": "", "PHOTO_MASTER_KEY_OLD": b64(randomKey())})
		for range 2 { // 重複啟動不可重複新增
			d := process(s, env)
			if on, err := d.Initialize(t.Context()); on || err != nil {
				t.Fatalf("不應啟用：%v %v", on, err)
			}
			if _, ok, err := d.Active(t.Context(), PurposeJWT); ok || err != nil {
				t.Fatalf("未啟用時沒有使用中的金鑰：%v %v", ok, err)
			}
			if keys, err := d.Legacy(t.Context(), PurposeJWT); len(keys) != 0 || err != nil {
				t.Fatalf("未啟用時沒有相容金鑰：%d %v", len(keys), err)
			}
			if _, err := d.ByID(t.Context(), PurposeJWT, testKID); err == nil || err.Error() != "Keyring is not enabled" {
				t.Fatalf("未啟用時不可指定金鑰：%v", err)
			}
			if n := count(t, s, "true"); n != 3 {
				t.Fatalf("應備妥 3 把，得到 %d", n)
			}
		}
	})
	t.Run("沒有任何設定時維持停用", func(t *testing.T) {
		s := testdb.New(t)
		if on, err := process(s, vars{}).Initialize(t.Context()); on || err != nil || count(t, s, "true") != 0 {
			t.Fatalf("應維持停用：%v %v", on, err)
		}
	})
	t.Run("缺金鑰或解不開時停止啟動", func(t *testing.T) {
		s, env := testdb.New(t), newVars()
		refuse(t, s, env.with(vars{"KEYRING_ROOT_KEK": ""}), "KEYRING_ENABLE=true requires KEYRING_ROOT_KEK")
		refuse(t, s, env.with(vars{"KEYRING_ROOT_KEK": b64(randomKey()[:31])}), "must decode to exactly 32 bytes")
		refuse(t, s, env.with(vars{"JWT_SECRET": ""}), "Missing initial jwt key")
		refuse(t, s, env.with(vars{"JWT_SECRET": "please-change-this-secret"}), "Missing initial jwt key")
		refuse(t, s, env.with(vars{"API_TOKEN_ENCRYPTION_KEY": ""}), "Missing initial api-token key")
		refuse(t, s, env.with(vars{"PHOTO_MASTER_KEY": b64(randomKey()[:16])}), "PHOTO_MASTER_KEY must decode to exactly 32 bytes")
		if testdb.One[int](t, s, "SELECT enabled FROM keyring_control") != 0 {
			t.Fatal("失敗時不可啟用")
		}
		start(t, s, env)
		refuse(t, s, env.with(vars{"KEYRING_ROOT_KEK": "", "KEYRING_ENABLE": ""}), "Keyring is enabled in the database but KEYRING_ROOT_KEK is missing")
		refuse(t, s, env.with(vars{"KEYRING_ROOT_KEK": b64(randomKey())}), "Could not unwrap jwt key")
		testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'retired' WHERE purpose = 'api-token'")
		refuse(t, s, env, "Keyring is enabled but the active api-token key is missing")
	})
	t.Run("備妥之後換了根金鑰就不啟用", func(t *testing.T) {
		s, env := testdb.New(t), newVars()
		if on, err := process(s, env.with(vars{"KEYRING_ENABLE": ""})).Initialize(t.Context()); on || err != nil {
			t.Fatalf("%v %v", on, err)
		}
		refuse(t, s, env.with(vars{"KEYRING_ROOT_KEK": b64(randomKey())}), "Could not unwrap jwt key")
		if testdb.One[int](t, s, "SELECT enabled FROM keyring_control") != 0 {
			t.Error("解不開既有的金鑰時不可啟用，否則改回環境變數也不能用")
		}
		start(t, s, env)
	})
	t.Run("前一把照片金鑰格式錯誤時整批還原", func(t *testing.T) {
		s, env := testdb.New(t), newVars().with(vars{"PHOTO_MASTER_KEY_OLD": "abc"})
		if _, err := process(s, env).Initialize(t.Context()); err == nil || !strings.Contains(err.Error(), "PHOTO_MASTER_KEY_OLD") {
			t.Fatalf("應拒絕：%v", err)
		}
		if count(t, s, "true") != 0 {
			t.Fatal("交易沒有還原")
		}
	})
	t.Run("等待其他初始化時可以取消", func(t *testing.T) {
		d := process(testdb.New(t), newVars())
		end, err := d.beginSetup(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		defer end()
		ctx, cancel := context.WithTimeout(t.Context(), 20*time.Millisecond)
		defer cancel()
		if _, err := d.Initialize(ctx); !errors.Is(err, context.DeadlineExceeded) {
			t.Fatalf("應停止等待：%v", err)
		}
	})
}

func TestReadStates(t *testing.T) {
	s, env := testdb.New(t), newVars()
	d := start(t, s, env)
	first := active(t, d, PurposeJWT)
	next := randomKey()
	add(t, s, env, PurposeJWT, testKID, "pending", next)
	expect := func(name string, key Key, err error, want []byte) {
		t.Helper()
		if want == nil && (err == nil || key.Secret != nil) || want != nil && (err != nil || !bytes.Equal(key.Secret, want)) {
			t.Fatalf("%s：%v", name, err)
		}
	}
	byID := func(kid string) (Key, error) { return d.ByID(t.Context(), PurposeJWT, kid) }
	pending := func(kid string) (Key, error) { return d.Pending(t.Context(), PurposeJWT, kid) }
	for _, kid := range []string{"k_unknown0", "k_unknown\x00", "x", ""} { // 編號由使用者提供，看不懂不是資料庫故障
		if _, err := byID(kid); !errors.Is(err, ErrUnknownKey) {
			t.Errorf("ByID(%q)：%v", kid, err)
		}
		if _, err := pending(kid); !errors.Is(err, ErrUnknownKey) {
			t.Errorf("Pending(%q)：%v", kid, err)
		}
	}

	key, err := pending(testKID)
	expect("輪替中的新金鑰", key, err, next)
	key, err = byID(testKID)
	expect("輪替中的金鑰還不能使用", key, err, nil)
	key, err = pending(first.KID)
	expect("使用中的金鑰不是輪替中", key, err, nil)
	key, err = d.ByID(t.Context(), PurposeAPIToken, first.KID)
	expect("不可跨用途讀取", key, err, nil)

	// 另一個程序完成輪替，這邊的下一次讀取就要換成新的。
	testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'previous' WHERE kid = $1", first.KID)
	testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'active' WHERE kid = $1", testKID)
	if got := active(t, d, PurposeJWT); got.KID != testKID {
		t.Fatal("輪替後仍使用舊金鑰")
	}
	key, err = byID(first.KID)
	expect("前一把仍可讀取", key, err, first.Secret)
	key, err = pending(testKID)
	expect("啟用後不再是輪替中", key, err, nil)
	legacy, err := d.Legacy(t.Context(), PurposeJWT)
	if err != nil || len(legacy) != 1 || legacy[0].KID != first.KID {
		t.Fatalf("舊格式仍應使用前一把：%v", err)
	}

	// 已在記憶體的金鑰停用後也不能再用。
	testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'retired' WHERE kid = $1", first.KID)
	key, err = byID(first.KID)
	expect("停用的金鑰", key, err, nil)
	if want := "Unknown or retired jwt key id " + first.KID; err.Error() != want {
		t.Fatalf("錯誤文字為 %q", err)
	}
	if legacy, err = d.Legacy(t.Context(), PurposeJWT); err != nil || len(legacy) != 0 {
		t.Fatalf("停用後沒有相容金鑰：%v", err)
	}

	testdb.Exec(t, s, "DROP INDEX idx_keyring_one_legacy_non_photo")
	testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'previous', accept_legacy = 1 WHERE kid = $1", first.KID)
	testdb.Exec(t, s, "UPDATE keyring_keys SET accept_legacy = 1 WHERE kid = $1", testKID)
	if _, err = d.Legacy(t.Context(), PurposeJWT); err == nil || err.Error() != "Multiple legacy jwt keys are enabled" {
		t.Fatalf("只有照片可以有多把：%v", err)
	}
}

func TestStateFollowsDatabase(t *testing.T) {
	s, env := testdb.New(t), newVars()
	reader := process(s, env.with(vars{"KEYRING_ENABLE": ""}))
	if on, err := reader.Initialize(t.Context()); on || err != nil {
		t.Fatal(on, err)
	}
	blind := process(s, vars{})
	if on, err := blind.Enabled(t.Context()); on || err != nil {
		t.Fatal(on, err)
	}
	start(t, s, env)
	if on, err := reader.Enabled(t.Context()); !on || err != nil {
		t.Fatalf("其他程序啟用後應跟著啟用：%v %v", on, err)
	}
	if _, err := blind.Enabled(t.Context()); err == nil {
		t.Fatal("沒有 root KEK 的程序不可當成未啟用")
	}
	// 還原到未啟用的資料庫。
	testdb.Exec(t, s, "UPDATE keyring_control SET enabled = 0")
	if on, err := reader.Enabled(t.Context()); on || err != nil {
		t.Fatalf("應跟著停用：%v %v", on, err)
	}
	reader.ClearCache()
	if reader.checked || reader.enabled || len(reader.unlocked) != 0 {
		t.Fatal("清除後仍留有狀態")
	}
}

func TestCallerOwnsSecret(t *testing.T) {
	s, env := testdb.New(t), newVars().with(vars{"PHOTO_MASTER_KEY": b64(randomKey())})
	d := start(t, s, env)
	want := bytes.Clone(active(t, d, PurposePhoto).Secret)
	kid := active(t, d, PurposePhoto).KID
	testdb.Together(testdb.Workers, func(i int) {
		for range 5 {
			key, ok, err := d.Active(t.Context(), PurposePhoto)
			if err != nil || !ok || !bytes.Equal(key.Secret, want) {
				t.Errorf("使用中的金鑰被改動：%v", err)
			}
			clear(key.Secret)
			if key, err = d.ByID(t.Context(), PurposePhoto, kid); err != nil || !bytes.Equal(key.Secret, want) {
				t.Errorf("指定的金鑰被改動：%v", err)
			}
			clear(key.Secret)
			keys, err := d.Legacy(t.Context(), PurposePhoto)
			if err != nil || len(keys) != 1 || !bytes.Equal(keys[0].Secret, want) {
				t.Errorf("相容金鑰被改動：%v", err)
			}
			for _, k := range keys {
				clear(k.Secret)
			}
			if i == 0 {
				d.ClearCache()
			}
		}
	})
}

func TestCreateFreshKeyring(t *testing.T) {
	s, env := testdb.New(t), newVars().with(vars{"PHOTO_MASTER_KEY": b64(randomKey())})
	d := start(t, s, env)
	old := active(t, d, PurposeJWT)
	add(t, s, env, PurposeJWT, testKID, "pending", randomKey())
	// 舊版匯出檔沒有後來新增的欄位，也沒有設定列。
	testdb.Exec(t, s, "DROP TABLE keyring_control")
	preserved, err := d.PreserveRootKEK(t.Context())
	if err != nil || preserved != nil {
		t.Fatalf("環境變數來源沒有要保留的密文：%v", err)
	}
	for range 2 {
		kids, err := d.CreateFreshKeyring(t.Context(), nil)
		if err != nil || len(kids) != 3 {
			t.Fatalf("建立失敗：%d %v", len(kids), err)
		}
		if n := count(t, s, "status = 'active' AND accept_legacy = 0"); n != 3 || count(t, s, "true") != 3 {
			t.Fatalf("應只剩 3 把新金鑰，得到 %d", n)
		}
		for _, p := range Purposes {
			if key := active(t, d, p); key.KID != kids[p] || len(key.Secret) != keyBytes || bytes.Equal(key.Secret, old.Secret) {
				t.Fatalf("%s 沒有換成新的金鑰", p)
			}
		}
	}
	if _, err := d.ByID(t.Context(), PurposeJWT, old.KID); err == nil {
		t.Fatal("舊金鑰仍可使用")
	}
	if _, err := process(s, vars{}).CreateFreshKeyring(t.Context(), nil); err == nil || count(t, s, "true") != 3 {
		t.Fatalf("沒有 root KEK 時不可刪除既有金鑰：%v", err)
	}
	if _, err := d.CreateFreshKeyring(t.Context(), &PreservedRootKEK{Wrapped: "vault:v1:x"}); err == nil {
		t.Fatal("來源不符時應拒絕")
	}
}
