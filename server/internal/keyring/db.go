package keyring

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// Purposes 對應 KEYRING_PURPOSES。
var Purposes = []Purpose{PurposeJWT, PurposeAPIToken, PurposePhoto}

// 這兩種用途一定要有使用中的金鑰，照片金鑰則是選用。
var requiredPurposes = []Purpose{PurposeJWT, PurposeAPIToken}

// ConfigurationError 對應 KeyringConfigurationError。文字不含任何金鑰內容。
type ConfigurationError string

func (e ConfigurationError) Error() string { return string(e) }

func configError(format string, args ...any) error {
	return ConfigurationError(fmt.Sprintf(format, args...))
}

// unknownKeyError 的文字和其他設定錯誤相同，另外可以用 ErrUnknownKey 判斷。
type unknownKeyError struct{ error }

func (e unknownKeyError) Unwrap() []error { return []error{e.error, ErrUnknownKey} }

func unknownKey(format string, args ...any) error {
	return unknownKeyError{configError(format, args...)}
}

// Options 的每一項都必填，由主程式從 core.Deps 的同名欄位帶入。
type Options struct {
	Store *store.Store
	Env   config.Env
	Now   func() time.Time
	HTTP  *http.Client // 只有 KEYRING_ROOT_KEK_PROVIDER=openbao 時才會連線
	Log   *slog.Logger
}

// DB 是存在資料庫的金鑰環，對應 lib/keyring.ts。可以同時使用。
//
// 記憶體只留解開後的金鑰，狀態每次都查資料庫，其他程序輪替後才會立刻生效。
type DB struct {
	o       Options
	q       *dbq.Queries
	timeout time.Duration

	// 同一個程序只讓一個初始化進行。用 channel 是為了等待時可以取消。
	setup chan struct{}

	mu       sync.Mutex // 保護以下欄位，持有時不做資料庫或網路工作
	checked  bool
	enabled  bool
	baoRoot  []byte // OpenBao 解開的 root KEK，設定後不再改動
	unlocked map[string][]byte
}

var _ Ring = (*DB)(nil)

func NewDB(o Options) *DB {
	return &DB{
		o: o, q: dbq.New(o.Store.Pool), timeout: openBaoTimeout,
		setup: make(chan struct{}, 1), unlocked: map[string][]byte{},
	}
}

func (d *DB) beginSetup(ctx context.Context) (end func(), err error) {
	select {
	case d.setup <- struct{}{}:
		return func() { <-d.setup }, nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// Initialize 依序對應 resolveRootKek 與 initializeKeyring，在資料表建立後、接受請求前執行。
//
// 回傳錯誤時必須停止啟動。和 Node 不同的是不會執行 ensureEnvSecrets：
// 過渡期由 Node 先產生金鑰，這裡只讀取。
func (d *DB) Initialize(ctx context.Context) (bool, error) {
	end, err := d.beginSetup(ctx)
	if err != nil {
		return false, err
	}
	defer end()
	if err := d.resolveRootKEK(ctx); err != nil {
		return false, err
	}
	root, err := d.rootKEK()
	if err != nil {
		return false, err
	}
	enabled, err := d.q.KeyringEnabled(ctx)
	if err != nil {
		return false, err
	}
	activate := d.activationRequested()
	if root == nil {
		d.setState(false)
		if enabled {
			return false, configError("Keyring is enabled in the database but KEYRING_ROOT_KEK is missing")
		}
		if activate {
			return false, configError("KEYRING_ENABLE=true requires KEYRING_ROOT_KEK")
		}
		return false, nil
	}
	if !enabled {
		err := d.o.Store.InTx(ctx, func(tx pgx.Tx) error { return d.seed(ctx, tx, root, activate) })
		d.clearKeys()
		if err != nil {
			return false, err
		}
	}
	if enabled, err = d.q.KeyringEnabled(ctx); err != nil {
		return false, err
	}
	if err := d.validate(ctx, d.q, root); err != nil {
		return false, err
	}
	d.setState(enabled)
	return enabled, nil
}

func (d *DB) setState(enabled bool) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.checked, d.enabled = true, enabled
}

func (d *DB) activationRequested() bool {
	return strings.ToLower(trim(d.o.Env.Get("KEYRING_ENABLE"))) == "true"
}

func (d *DB) rootKEK() ([]byte, error) {
	if d.usesOpenBao() {
		d.mu.Lock()
		defer d.mu.Unlock()
		return d.baoRoot, nil
	}
	root, err := ParseRootKEK(d.o.Env.Get("KEYRING_ROOT_KEK"))
	if err != nil {
		return nil, ConfigurationError(err.Error())
	}
	return root, nil
}

func (d *DB) requireRootKEK() ([]byte, error) {
	root, err := d.rootKEK()
	if err == nil && root == nil {
		err = configError("KEYRING_ROOT_KEK is missing")
	}
	return root, err
}

// configured 對應 valueForPurpose，沒有設定時回傳 nil。
func (d *DB) configured(p Purpose) ([]byte, error) {
	name := map[Purpose]string{
		PurposeJWT: "JWT_SECRET", PurposeAPIToken: "API_TOKEN_ENCRYPTION_KEY", PurposePhoto: "PHOTO_MASTER_KEY",
	}[p]
	raw := trim(d.o.Env.Get(name))
	// Node 的 ensureEnvSecrets 會先換掉範例密鑰，所以它從來不會進到金鑰環。
	if raw == "" || p == PurposeJWT && raw == "please-change-this-secret" {
		return nil, nil
	}
	if p != PurposePhoto {
		return []byte(raw), nil
	}
	key, ok := decodeExact(base64.StdEncoding, raw)
	if !ok || len(key) != keyBytes {
		return nil, configError("PHOTO_MASTER_KEY must decode to exactly %d bytes", keyBytes)
	}
	return key, nil
}

// seed 對應 seedInitialKeys 的交易內容。
func (d *DB) seed(ctx context.Context, tx pgx.Tx, root []byte, activate bool) error {
	q := dbq.New(tx)
	if err := q.KeyringLockInitialize(ctx); err != nil {
		return err
	}
	if enabled, err := q.KeyringEnabled(ctx); err != nil || enabled {
		return err
	}
	for _, p := range Purposes {
		_, err := q.KeyringActiveKey(ctx, string(p))
		if err == nil {
			continue
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		secret, err := d.configured(p)
		if err != nil {
			return err
		}
		if secret == nil {
			continue
		}
		if _, err := d.insert(ctx, q, p, secret, root, "active", true); err != nil {
			return err
		}
	}
	if err := d.seedPreviousPhoto(ctx, q, root); err != nil {
		return err
	}
	for _, p := range requiredPurposes {
		if _, err := q.KeyringActiveKey(ctx, string(p)); errors.Is(err, pgx.ErrNoRows) {
			return configError("Missing initial %s key; configure its environment variable", p)
		} else if err != nil {
			return err
		}
	}
	if !activate {
		return nil
	}
	// 先確認根金鑰解得開再啟用。Node 相反：根金鑰填錯時會留下已啟用、卻不能用的狀態。
	if err := d.validate(ctx, q, root); err != nil {
		return err
	}
	return q.KeyringEnable(ctx, d.o.Now().UnixMilli())
}

// seedPreviousPhoto 收進 PHOTO_MASTER_KEY_OLD，已經有同一把就不重複新增。
func (d *DB) seedPreviousPhoto(ctx context.Context, q *dbq.Queries, root []byte) error {
	previous, err := LoadPreviousMasterKey(d.o.Env)
	if err != nil || previous == nil {
		return err
	}
	defer clear(previous)
	rows, err := q.KeyringLegacyKeys(ctx, string(PurposePhoto))
	if err != nil {
		return err
	}
	found := false
	for _, row := range rows {
		key, err := d.unwrap(row, root)
		if err != nil {
			return err
		}
		found = found || bytes.Equal(key.Secret, previous)
		clear(key.Secret)
	}
	if found {
		return nil
	}
	_, err = d.insert(ctx, q, PurposePhoto, previous, root, "previous", true)
	return err
}

// insert 對應 wrapAndInsert。交易可能還原，所以不先放進記憶體。
func (d *DB) insert(ctx context.Context, q *dbq.Queries, p Purpose, secret, root []byte, status string, legacy bool) (string, error) {
	var id [12]byte
	rand.Read(id[:])
	kid := "k_" + base64.RawURLEncoding.EncodeToString(id[:])
	w, err := WrapPurposeKey(secret, root, string(p), kid)
	if err != nil {
		return "", fmt.Errorf("無法包裝 %s 金鑰：%w", p, err)
	}
	var acceptLegacy int64
	if legacy {
		acceptLegacy = 1
	}
	return kid, q.KeyringInsertKey(ctx, dbq.KeyringInsertKeyParams{
		Kid: kid, Purpose: string(p), WrappedKey: w.Ciphertext, WrapIv: w.IV, WrapTag: w.Tag,
		Status: status, AcceptLegacy: acceptLegacy, CreatedAt: d.o.Now().UnixMilli(),
	})
}

// validate 對應 validateActiveKeys。
func (d *DB) validate(ctx context.Context, q *dbq.Queries, root []byte) error {
	for _, p := range Purposes {
		row, err := q.KeyringActiveKey(ctx, string(p))
		if errors.Is(err, pgx.ErrNoRows) {
			if p == PurposePhoto {
				continue
			}
			return configError("Keyring is enabled but the active %s key is missing", p)
		}
		if err != nil {
			return err
		}
		key, err := d.unwrap(row, root)
		if err != nil {
			return err
		}
		clear(key.Secret)
	}
	return nil
}

// unwrap 對應 unwrapRow，回傳呼叫端自己的副本。
func (d *DB) unwrap(row dbq.KeyringKey, root []byte) (Key, error) {
	name := row.Purpose + ":" + row.Kid
	d.mu.Lock()
	secret := bytes.Clone(d.unlocked[name])
	d.mu.Unlock()
	if secret != nil {
		return Key{KID: row.Kid, Secret: secret}, nil
	}
	secret, err := UnwrapPurposeKey(WrappedKey{IV: row.WrapIv, Tag: row.WrapTag, Ciphertext: row.WrappedKey}, root, row.Purpose, row.Kid)
	if err != nil {
		return Key{}, configError("Could not unwrap %s key %s; verify KEYRING_ROOT_KEK", row.Purpose, row.Kid)
	}
	d.mu.Lock()
	d.unlocked[name] = bytes.Clone(secret)
	d.mu.Unlock()
	return Key{KID: row.Kid, Secret: secret}, nil
}

func (d *DB) clearKeys() {
	d.mu.Lock()
	defer d.mu.Unlock()
	for _, secret := range d.unlocked {
		clear(secret)
	}
	clear(d.unlocked)
}

// ClearCache 對應 clearKeyringCache。還原或匯入資料庫後呼叫，下次使用會重新檢查。
func (d *DB) ClearCache() {
	d.clearKeys()
	d.mu.Lock()
	defer d.mu.Unlock()
	d.checked, d.enabled = false, false
}
