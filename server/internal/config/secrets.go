package config

import (
	"bytes"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"maps"
	"math/big"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

const placeholderJWT = "please-change-this-secret"

// Options 調整 LoadWith 的行為，零值等於 Load。
type Options struct {
	// Base 是優先讀取的環境變數，沒有指定時用 FromOS()。
	Base Env
	// GenerateSecrets 讓 Go 自行產生缺少的金鑰並寫入檔案。
	// 過渡期由 Node 產生，階段 7 移除 Node 後才開啟。
	GenerateSecrets bool

	wait     time.Duration // 等 Node 產生必要金鑰的上限
	waitPush time.Duration // 只缺推播金鑰時的上限
}

// Load 讀取設定。順序是環境變數、ENV_PATH 檔案、<ENV_PATH>.generated-secrets。
//
// Go 只讀不寫。第一次啟動時金鑰由 Node 產生，這裡最多等 30 秒，仍缺少就回傳錯誤。
func Load(log *slog.Logger) (Env, error) { return LoadWith(log, Options{}) }

// LoadWith 對應 ensureEnvSecrets，並可指定環境變數來源與是否產生金鑰。
func LoadWith(log *slog.Logger, o Options) (Env, error) {
	if o.Base.lookup == nil {
		o.Base = FromOS()
	}
	if o.wait == 0 {
		o.wait, o.waitPush = defaultLock.wait, 5*time.Second
	}
	path := o.Base.Get("ENV_PATH")
	if path == "" {
		dir, err := os.Getwd()
		if err != nil {
			return Env{}, err
		}
		path = filepath.Join(dir, ".env")
	}
	if o.GenerateSecrets {
		var env Env
		err := defaultLock.do(path, func() (err error) {
			env, err = generateMissing(log, o.Base, path)
			return err
		})
		return env, err
	}
	return waitForSecrets(log, o, path)
}

// waitForSecrets 不需要上鎖：Node 以改名和硬連結更換檔案，讀到的一定是完整內容。
func waitForSecrets(log *slog.Logger, o Options, path string) (Env, error) {
	start, announced := time.Now(), false
	for {
		content, unreadable := readEnvFile(path)
		env := fromFile(o.Base, path, content)
		need := missing(env)
		if !need.any() || unreadable != nil {
			return env, readable(log, need, unreadable)
		}
		generated, err := readGenerated(path)
		if err == nil && generated != nil {
			env.apply(need.pick(*generated))
			return env, nil
		}
		required := need.jwt || need.api
		if err != nil && required {
			return Env{}, err
		}
		limit := o.waitPush
		if required {
			limit = o.wait
		}
		if err != nil || time.Since(start) >= limit {
			if required {
				return Env{}, fmt.Errorf("缺少 JWT_SECRET 或 API_TOKEN_ENCRYPTION_KEY，等了 %s 仍讀不到 Node 產生的金鑰，請確認兩者使用同一個 ENV_PATH: %s", limit, path)
			}
			// 推播是選用功能，沒有金鑰不阻擋啟動。
			log.Warn("沒有可用的推播金鑰，請讓各執行個體共用可寫入的 ENV_PATH，或設定同一組 VAPID_PUBLIC_KEY 與 VAPID_PRIVATE_KEY", "err", err)
			return env, nil
		}
		if !announced {
			announced = true
			log.Info("等待 Node 產生金鑰", "env_path", path)
		}
		time.Sleep(100 * time.Millisecond)
	}
}

// generateMissing 對應 ensureEnvSecretsLocked，呼叫前必須已取得 ENV_PATH 的鎖。
func generateMissing(log *slog.Logger, base Env, path string) (Env, error) {
	content, unreadable := readEnvFile(path)
	env := fromFile(base, path, content)
	need := missing(env)
	if !need.any() || unreadable != nil {
		return env, readable(log, need, unreadable)
	}
	required := need.jwt || need.api
	secrets, err := getOrCreateGenerated(path)
	if err != nil {
		if required {
			return Env{}, err
		}
		// 唯讀的部署仍可用只存在於這次執行的推播金鑰，資料庫的公鑰紀錄會擋下不一致的執行個體。
		log.Error("無法保存推播金鑰，其他執行個體的推播可能停用。請使用可寫入的 ENV_PATH，或設定同一組 VAPID 金鑰", "err", err)
		if secrets, err = newSecrets(); err != nil {
			return Env{}, err
		}
	}
	updates := need.pick(secrets)
	if err := replaceFile(path, updateEnvFile(content, updates)); err != nil {
		if required {
			return Env{}, err
		}
		log.Error("無法把推播金鑰寫回 ENV_PATH", "err", err)
	}
	env.apply(updates)
	return env, nil
}

// readable 處理讀不到設定檔的情況。金鑰都由環境變數提供時照常啟動，
// 缺少金鑰時停止，不能產生新的：檔案裡可能已經有一組，換掉之後舊資料會解不開。
func readable(log *slog.Logger, need needs, err error) error {
	switch {
	case err == nil:
		return nil
	case need.jwt || need.api:
		return err
	}
	log.Warn("讀不到設定檔，只使用環境變數。請確認 ENV_PATH 的檔案權限", "push_disabled", need.vapid, "err", err)
	return nil
}

// fromFile 對應 hydrateProcessEnv：環境變數沒有設定或是空字串時才採用檔案的值。
func fromFile(base Env, path, content string) Env {
	values := parseEnvFile(content)
	seen := maps.Clone(values)
	for key := range values {
		if base.Get(key) != "" {
			delete(values, key)
		}
	}
	return Env{lookup: base.lookup, names: base.names, file: &fileVars{path: path, values: values, seen: seen}}
}

func (e Env) apply(updates []pair) {
	for _, u := range updates {
		e.file.values[u.key] = u.value
	}
}

type secrets struct{ jwt, api, vapidPublic, vapidPrivate string }

func (s secrets) pairs() []pair {
	return []pair{
		{"JWT_SECRET", s.jwt},
		{"API_TOKEN_ENCRYPTION_KEY", s.api},
		{"VAPID_PUBLIC_KEY", s.vapidPublic},
		{"VAPID_PRIVATE_KEY", s.vapidPrivate},
	}
}

type needs struct{ jwt, api, vapid bool }

func missing(env Env) needs {
	jwt := env.Get("JWT_SECRET")
	return needs{
		jwt:   jwt == "" || jwt == placeholderJWT,
		api:   env.Get("API_TOKEN_ENCRYPTION_KEY") == "",
		vapid: !ValidVAPIDKeyPair(env.Get("VAPID_PUBLIC_KEY"), env.Get("VAPID_PRIVATE_KEY")),
	}
}

func (n needs) any() bool { return n.jwt || n.api || n.vapid }

func (n needs) pick(s secrets) []pair {
	all := s.pairs()
	var out []pair
	if n.jwt {
		out = append(out, all[0])
	}
	if n.api {
		out = append(out, all[1])
	}
	if n.vapid {
		out = append(out, all[2:]...)
	}
	return out
}

func generatedPath(envPath string) string { return envPath + ".generated-secrets" }

// readGenerated 在檔案不存在時回傳 nil。內容不完整時回傳錯誤，不能重新產生，
// 否則會換掉已經用來加密資料的金鑰。
func readGenerated(envPath string) (*secrets, error) {
	file := generatedPath(envPath)
	b, err := os.ReadFile(file)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	v := parseEnvFile(string(b))
	s := secrets{v["JWT_SECRET"], v["API_TOKEN_ENCRYPTION_KEY"], v["VAPID_PUBLIC_KEY"], v["VAPID_PRIVATE_KEY"]}
	if s.jwt == "" || s.api == "" || !ValidVAPIDKeyPair(s.vapidPublic, s.vapidPrivate) {
		return nil, fmt.Errorf("金鑰檔 %s 不完整或無效，備份目前使用的 ENV_PATH 與這個檔案之前請勿刪除", file)
	}
	return &s, nil
}

// getOrCreateGenerated 對應 getOrCreateGeneratedSecrets。硬連結遇到已存在的檔案會失敗，
// 即使鎖因逾時被別的程式清掉，也只會有一組金鑰成立。
func getOrCreateGenerated(envPath string) (secrets, error) {
	if existing, err := readGenerated(envPath); err != nil {
		return secrets{}, err
	} else if existing != nil {
		return *existing, nil
	}
	candidate, err := newSecrets()
	if err != nil {
		return secrets{}, err
	}
	file := generatedPath(envPath)
	temporary, err := writeTemp(file, updateEnvFile("", candidate.pairs()))
	if err != nil {
		return secrets{}, err
	}
	defer func() { _ = os.Remove(temporary) }()
	err = os.Link(temporary, file)
	if err == nil {
		return candidate, nil
	}
	if !errors.Is(err, fs.ErrExist) {
		return secrets{}, err
	}
	winner, err := readGenerated(envPath)
	if err == nil && winner == nil {
		err = fmt.Errorf("其他程式產生的金鑰檔消失: %s", file)
	}
	if err != nil {
		return secrets{}, err
	}
	return *winner, nil
}

func newSecrets() (secrets, error) {
	public, private, err := NewVAPIDKeys()
	if err != nil {
		return secrets{}, err
	}
	jwt, err := randomText(64)
	if err != nil {
		return secrets{}, err
	}
	api, err := randomText(64)
	return secrets{jwt, api, public, private}, err
}

// randomText 對應 generateSecret，只用英文字母與數字。
func randomText(length int) (string, error) {
	const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
	out := make([]byte, length)
	for i := range out {
		n, err := rand.Int(rand.Reader, big.NewInt(int64(len(chars))))
		if err != nil {
			return "", err
		}
		out[i] = chars[n.Int64()]
	}
	return string(out), nil
}

// NewVAPIDKeys 對應 generateVapidKeys：P-256 未壓縮公鑰與 32 位元組私鑰，以 base64url 表示。
func NewVAPIDKeys() (public, private string, err error) {
	key, err := ecdh.P256().GenerateKey(rand.Reader)
	if err != nil {
		return "", "", err
	}
	return base64.RawURLEncoding.EncodeToString(key.PublicKey().Bytes()), base64.RawURLEncoding.EncodeToString(key.Bytes()), nil
}

var base64URL = regexp.MustCompile(`^[A-Za-z0-9_-]+={0,2}$`)

// ValidVAPIDKeyPair 對應 isValidVapidKeyPair，會確認兩把金鑰相配。
func ValidVAPIDKeyPair(public, private string) bool {
	decode := func(s string) []byte {
		s = textx.Trim(s)
		if !base64URL.MatchString(s) {
			return nil
		}
		b, err := base64.RawURLEncoding.DecodeString(strings.TrimRight(s, "="))
		if err != nil {
			return nil
		}
		return b
	}
	key, err := ecdh.P256().NewPrivateKey(decode(private))
	return err == nil && bytes.Equal(key.PublicKey().Bytes(), decode(public))
}
