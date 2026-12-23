package login

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base32"
	"encoding/hex"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

func sha256Hex(s string) string {
	sum := sha256.Sum256([]byte(s))
	return hex.EncodeToString(sum[:])
}

// sameHash 以固定時間比較兩個十六進位雜湊。
func sameHash(a, b string) bool {
	x, e1 := hex.DecodeString(a)
	y, e2 := hex.DecodeString(b)
	return e1 == nil && e2 == nil && len(x) > 0 && subtle.ConstantTimeCompare(x, y) == 1
}

// Crockford base32：沒有 I、L、O、U，抄寫時才不會看錯。
var crockford = base32.NewEncoding("0123456789ABCDEFGHJKMNPQRSTVWXYZ").WithPadding(base32.NoPadding)

// generateRecoveryCode 對應 generateRecoveryCode：160 位元的亂數，每 4 個字元以 - 分組。
func generateRecoveryCode() string {
	var b [20]byte
	rand.Read(b[:])
	raw := crockford.EncodeToString(b[:])
	groups := make([]string, 0, len(raw)/4)
	for ; raw != ""; raw = raw[4:] {
		groups = append(groups, raw[:4])
	}
	return strings.Join(groups, "-")
}

var (
	notCodeChar = regexp.MustCompile(`[^0-9A-Z]`)
	lookalikes  = strings.NewReplacer("I", "1", "L", "1", "O", "0", "U", "V")
)

// normalizeRecoveryCode 對應 normalizeRecoveryCode，接受小寫、空白和容易看錯的字元。
func normalizeRecoveryCode(input any) string {
	return lookalikes.Replace(notCodeChar.ReplaceAllString(textx.Upper(jsin.String(input)), ""))
}

// hashRecoveryCode 對應 hashRecoveryCode（第 2 版雜湊）。
func hashRecoveryCode(normalized string) string { return sha256Hex("recovery-code:" + normalized) }

// matchRecoveryCode 對應 verifyRecoveryCodeHash。第 1 版是早期以 JWT_SECRET 計算的雜湊，
// 換過 JWT_SECRET 時改由 RECOVERY_CODE_LEGACY_PEPPER 提供原本的值。
func (s *Service) matchRecoveryCode(normalized, stored string, version int64) bool {
	switch version {
	case 0, 1:
		pepper := s.d.Env.Get("RECOVERY_CODE_LEGACY_PEPPER")
		if pepper == "" {
			pepper = s.d.Env.Get("JWT_SECRET")
		}
		if pepper == "" {
			return false
		}
		mac := hmac.New(sha256.New, []byte(pepper))
		mac.Write([]byte("recovery-code:" + normalized))
		return sameHash(hex.EncodeToString(mac.Sum(nil)), stored)
	case 2:
		return sameHash(hashRecoveryCode(normalized), stored)
	}
	return false
}
