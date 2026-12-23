// Package smartassist 依歷史交易提示分類與固定收支，對應 lib/smartAssist.ts、
// lib/smartCategorySuggestions.ts、lib/recurringDetection.ts 與
// lib/bankBackfillCategorySuggestions.ts。只在本機計算，不呼叫外部服務。
//
// 建議只用同一個資料擁有者（OwnerID）的紀錄計算，開關則看操作者本人（ActorID）的設定。
//
// 這個套件匯入 recurring，所以 recurring 不能反過來匯入它。固定收支的 API 要核對建議時，
// 在 routes 把 SuggestionActive 當成參數傳進去：
//
//	add("recurring", func(rt *httpapi.Router, d *core.Deps) { recurring.Register(rt, d, smartassist.SuggestionActive) })
package smartassist

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// Enabled 對應 isSmartAssistEnabled。沒有設定時視為開啟。
func Enabled(ctx context.Context, db dbq.DBTX, actorID string) (bool, error) {
	on, err := dbq.New(db).SmartassistEnabled(ctx, actorID)
	if errors.Is(err, pgx.ErrNoRows) {
		return true, nil
	}
	return on != 0, err
}
