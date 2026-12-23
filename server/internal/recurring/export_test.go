package recurring

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
)

// 併發測試要分開驗證擁有者鎖與資料列鎖，所以直接呼叫裡面的步驟。
var Lock = lock

func Post(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID, id, timezone string) (int, error) {
	return handlers{d: d}.post(ctx, tx, ownerID, id, timezone)
}

var (
	OriginalAmount = originalAmount
	Reschedule     = reschedule
)
