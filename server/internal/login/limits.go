package login

import (
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const throttleWindow = 15 * time.Minute

// recoveryLimits 限制猜測復原碼的次數。復原碼是 160 位元的亂數，猜不到，限制來源 IP 就夠。
// 不以信箱計次：信箱不是秘密，那樣任何人都能擋住別人復原。
type recoveryLimits struct{ ip, code *httpapi.Limiter }

func newRecoveryLimits() recoveryLimits {
	return recoveryLimits{
		ip: httpapi.NewLimiter(10, throttleWindow), code: httpapi.NewLimiter(3, throttleWindow),
	}
}

// allow 對應 checkRecoveryThrottle。兩種額度每次都要計入，不能前一項不通過就略過後面的。
func (l recoveryLimits) allow(ip, code string) bool {
	byIP, byCode := l.ip.Allow(ip), l.code.Allow(hashRecoveryCode(code))
	return byIP && byCode
}

// setupLimits 限制猜測首次設定憑證的次數，換來源 IP 也會受全站額度限制。
type setupLimits struct{ ip, global *httpapi.Limiter }

func newSetupLimits() setupLimits {
	return setupLimits{ip: httpapi.NewLimiter(8, throttleWindow), global: httpapi.NewLimiter(40, throttleWindow)}
}

// allow 對應 checkSetupThrottle，無論結果如何都計入兩種額度。
func (l setupLimits) allow(ip string) bool {
	byIP, global := l.ip.Allow(ip), l.global.Allow("global")
	return byIP && global
}
