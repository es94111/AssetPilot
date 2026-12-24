package dividends

import (
	"context"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// RuleCases 是共用案例，給外部測試使用。
var RuleCases = ruleCases

// NoWait 讓外部測試不必真的等待每次查詢的間隔。
func NoWait(d *core.Deps) {
	From(d).wait = func(context.Context, time.Duration) error { return nil }
}
