package login

import (
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const throttleWindow = 15 * time.Minute

// recoveryLimits 限制猜測復原碼的次數。
type recoveryLimits struct{ ip, account, code *httpapi.Limiter }

func newRecoveryLimits() recoveryLimits {
	return recoveryLimits{
		ip: httpapi.NewLimiter(10, throttleWindow), account: httpapi.NewLimiter(5, throttleWindow), code: httpapi.NewLimiter(3, throttleWindow),
	}
}

// allow 對應 checkRecoveryThrottle。三種額度每次都要計入，不能前一項不通過就略過後面的。
func (l recoveryLimits) allow(ip, email, code string) bool {
	byIP := l.ip.Allow(ip)
	byAccount := l.account.Allow(sha256Hex(email)) // 存雜湊，很長的輸入才不會佔用記憶體
	byCode := l.code.Allow(hashRecoveryCode(code))
	return byIP && byAccount && byCode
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
