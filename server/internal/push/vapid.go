package push

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	publicKeyEnv  = "VAPID_PUBLIC_KEY"
	privateKeyEnv = "VAPID_PRIVATE_KEY"
)

// errNoKeys 是自己沒有金鑰，資料庫卻已經登記過。不能換掉登記的，所以這個執行個體沒有瀏覽器推播。
var errNoKeys = errors.New("沒有推播金鑰，資料庫已經登記過另一組，請填回原本的 VAPID_PUBLIC_KEY 與 VAPID_PRIVATE_KEY")

var errKeyMismatch = errors.New("推播金鑰和資料庫登記的不同，請讓所有執行個體使用同一組 VAPID_PUBLIC_KEY 與 VAPID_PRIVATE_KEY")

// vapid 是伺服器對推播服務證明身分的金鑰。瀏覽器訂閱時綁定公鑰，換掉後所有人都要重新訂閱。
type vapid struct{ public, private string }

// keyring 記住已經核對過的金鑰。
type keyring struct {
	mu     sync.Mutex
	loaded *vapid
}

// load 對應 getVapidKeys。資料庫登記的公鑰和自己的不同時回傳錯誤，這個執行個體不能發送推播。
func (k *keyring) load(ctx context.Context, d *core.Deps) (vapid, error) {
	k.mu.Lock()
	defer k.mu.Unlock()
	current := vapid{textx.Trim(d.Env.Get(publicKeyEnv)), textx.Trim(d.Env.Get(privateKeyEnv))}
	valid := config.ValidVAPIDKeyPair(current.public, current.private)
	if k.loaded != nil && (!valid || current == *k.loaded) {
		return *k.loaded, nil
	}
	q := dbq.New(d.Store.Pool)
	if !valid {
		// Node 會先產生新金鑰並寫入檔案，才發現資料庫已經登記另一把。
		// 這裡先查登記，避免把用不了的金鑰寫進 ENV_PATH。
		if _, err := q.PushRegisteredKey(ctx); err == nil {
			if current == (vapid{}) {
				return vapid{}, errNoKeys
			}
			return vapid{}, errKeyMismatch
		} else if !errors.Is(err, pgx.ErrNoRows) {
			return vapid{}, err
		}
		var err error
		if current.public, current.private, err = config.NewVAPIDKeys(); err != nil {
			return vapid{}, err
		}
		if err := config.WriteEnvVars(d.Env, map[string]string{publicKeyEnv: current.public, privateKeyEnv: current.private}); err != nil {
			d.Log.Error("無法把推播金鑰寫入 ENV_PATH，重新啟動後推播會停用。請使用可寫入的 ENV_PATH，或設定 VAPID_PUBLIC_KEY 與 VAPID_PRIVATE_KEY", "err", err)
		}
	}
	if err := q.PushRegisterKey(ctx, dbq.PushRegisterKeyParams{PublicKey: current.public, Now: d.NowMS()}); err != nil {
		return vapid{}, err
	}
	registered, err := q.PushRegisteredKey(ctx)
	if err != nil {
		return vapid{}, err
	}
	if registered != current.public {
		return vapid{}, errKeyMismatch
	}
	k.loaded = &current
	return current, nil
}

// configured 對應 isWebPushConfigured。
func (s *Service) configured(ctx context.Context) (vapid, bool) {
	keys, err := s.keys.load(ctx, s.d)
	if err != nil {
		s.d.Log.Warn("推播沒有可用的金鑰", "err", err)
	}
	return keys, err == nil
}

// browser 是掃描時能不能用瀏覽器推播。keys 是空的時候只送手機。
type browser struct {
	keys    vapid
	foreign bool // 金鑰和資料庫登記的不同，可能有別的執行個體送得到瀏覽器
}

// channels 決定這次掃描送到哪裡。ok 是 false 時沒有任何管道。
//
// 資料庫暫時讀不到時回傳錯誤，不能當成沒有金鑰，否則瀏覽器會少收到這一則。
func (s *Service) channels(ctx context.Context) (to browser, ok bool, err error) {
	to.keys, err = s.keys.load(ctx, s.d)
	switch to.foreign = errors.Is(err, errKeyMismatch); {
	case err == nil:
		s.keyIssue.Store("")
		return to, true, nil
	case to.foreign || errors.Is(err, errNoKeys):
		phones := len(s.phones()) > 0
		if old, _ := s.keyIssue.Swap(err.Error()).(string); old != err.Error() { // 每個請求都會到這裡
			effect := "這個執行個體送不到瀏覽器"
			if to.foreign && phones {
				effect += "。有瀏覽器推播的人，要等 15 分鐘沒有別的執行個體送出，才會只通知手機"
			}
			s.d.Log.Warn("瀏覽器推播沒有可用的金鑰，"+effect, "err", err)
		}
		return to, phones, nil
	}
	return browser{}, false, err
}

// authorization 對應 web-push 的 getVapidHeaders（RFC 8292），簽章 12 小時內有效。
func (v vapid) authorization(origin, subject string, now time.Time) (string, error) {
	key, err := ecdsa.ParseRawPrivateKey(elliptic.P256(), decodeKey(v.private))
	if err != nil {
		return "", err
	}
	token, err := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.MapClaims{
		"aud": origin, "exp": now.Add(12 * time.Hour).Unix(), "sub": subject,
	}).SignedString(key)
	return "vapid t=" + token + ", k=" + strings.TrimRight(v.public, "="), err
}

// subject 對應 getVapidSubject：推播服務用來聯絡寄件者的網址或信箱，不能是空的。
func subject(env config.Env) string {
	if origin := config.AppOrigin(env); strings.HasPrefix(origin, "https://") {
		return origin
	}
	email := env.Get("ADMIN_EMAIL")
	if email == "" {
		email = env.Get("EMAIL_FROM")
	}
	if email = textx.Trim(email); email == "" {
		sum := sha256.Sum256([]byte(env.Get("HOSTNAME") + "|" + env.Get("DATABASE_URL")))
		return "mailto:admin@" + hex.EncodeToString(sum[:4]) + ".invalid"
	}
	if !strings.Contains(email, "@") {
		email = "admin@localhost"
	}
	return "mailto:" + email
}
