package webhooks

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const secretPrefix = "whsec_"

// newSecret 對應 generateWebhookSecret。
func newSecret() string {
	var b [32]byte
	rand.Read(b[:])
	return secretPrefix + base64.RawURLEncoding.EncodeToString(b[:])
}

// sign 對應 signWebhookPayload。body 必須是實際送出的那份位元組，接收端才驗得過。
func sign(secret, body string, seconds int64) string {
	at := strconv.FormatInt(seconds, 10)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(at + "." + body))
	return "t=" + at + ",v1=" + hex.EncodeToString(mac.Sum(nil))
}

func masterKey(d *core.Deps) (string, error) {
	key := textx.Trim(d.Env.Get("API_TOKEN_ENCRYPTION_KEY"))
	if key == "" {
		return "", &apitoken.Error{Message: "尚未設定 Webhook 簽章密鑰的加密主密鑰", Status: http.StatusInternalServerError, Code: "EncryptionKeyMissing"}
	}
	return key, nil
}

// EncryptSecret 對應 encryptWebhookSecret：金鑰環啟用時用 api-token 的使用中金鑰，
// 否則用 API_TOKEN_ENCRYPTION_KEY。主密鑰沒有設定或格式不對時，錯誤的型別是 *apitoken.Error。
//
// 會讀取金鑰環，要在資料庫交易「之前」呼叫。
func EncryptSecret(ctx context.Context, d *core.Deps, plain string) (string, error) {
	key, ok, err := d.Keys.Active(ctx, keyring.PurposeAPIToken)
	if err != nil {
		return "", err
	}
	if ok {
		defer clear(key.Secret)
		return keyring.EncryptVersionedSecret(plain, key.Secret, keyring.PurposeAPIToken, key.KID)
	}
	master, err := masterKey(d)
	if err != nil {
		return "", err
	}
	return encryptWithMaster(plain, master)
}

var hexText = regexp.MustCompile(`^[a-fA-F0-9]+$`)

// encryptWithMaster 對應 encryptWebhookSecretWithMaster。只有新增時檢查主密鑰的格式，
// 用較弱的舊密鑰加密的資料仍解得開。
func encryptWithMaster(plain, master string) (string, error) {
	valid := len(master) >= 64 && len(master)%2 == 0
	if !hexText.MatchString(master) {
		valid = strongBase64(master)
	}
	if !valid {
		return "", &apitoken.Error{
			Message: "Webhook 加密主密鑰須使用至少 32 位元組的隨機金鑰，例如由 openssl rand -hex 32 產生",
			Status:  http.StatusInternalServerError, Code: "EncryptionKeyInvalid",
		}
	}
	return keyring.EncryptSecret(plain, master)
}

// strongBase64 要求解碼後再編碼和原文相同，Go 的解碼會略過換行並接受多餘的尾端位元。
func strongBase64(s string) bool {
	for _, encoding := range []*base64.Encoding{base64.StdEncoding, base64.RawStdEncoding, base64.RawURLEncoding} {
		if b, err := encoding.DecodeString(s); err == nil && len(b) >= 32 && encoding.EncodeToString(b) == s {
			return true
		}
	}
	return false
}

// DecryptSecret 對應 decryptWebhookSecret，讀得懂新舊兩種格式。同樣要在交易之前呼叫。
func DecryptSecret(ctx context.Context, d *core.Deps, payload string) (string, error) {
	if kid, ok := keyring.VersionedSecretKID(payload); ok {
		key, err := d.Keys.ByID(ctx, keyring.PurposeAPIToken, kid)
		if err != nil {
			return "", err
		}
		defer clear(key.Secret)
		return keyring.DecryptVersionedSecret(payload, key.Secret, keyring.PurposeAPIToken, kid)
	}
	enabled, err := d.Keys.Enabled(ctx)
	if err != nil {
		return "", err
	}
	if !enabled {
		master, err := masterKey(d)
		if err != nil {
			return "", err
		}
		return decryptLegacy(payload, master)
	}
	keys, err := d.Keys.Legacy(ctx, keyring.PurposeAPIToken)
	if err != nil {
		return "", err
	}
	if len(keys) == 0 {
		return "", errors.New("Legacy webhook key is unavailable") //nolint:staticcheck // 文字和 Node 相同，會存進投遞紀錄
	}
	defer clear(keys[0].Secret)
	return decryptLegacy(payload, string(keys[0].Secret))
}

// decryptLegacy 的錯誤文字會存進投遞紀錄給使用者看，所以和 Node 相同。
func decryptLegacy(payload, master string) (string, error) {
	plain, err := keyring.DecryptSecret(payload, master)
	if err == nil {
		return plain, nil
	}
	parts := strings.Split(payload, ".")
	if len(parts) == 3 {
		if tag, err := base64.StdEncoding.DecodeString(parts[1]); err == nil && len(tag) == 16 {
			return "", errors.New("Unsupported state or unable to authenticate data") //nolint:staticcheck // 同上
		}
	}
	return "", errors.New("Webhook 簽章密鑰格式無效") //nolint:staticcheck // 同上
}
