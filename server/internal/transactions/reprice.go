package transactions

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// Reprice 只把一筆收入或支出換成新的金額，日期、分類、帳戶與備註都不動。手續費跟著改，並寫入 Webhook。
// 回傳提交後要做的工作。呼叫前要先拿交易鎖，txID 一定要存在。
func Reprice(ctx context.Context, tx pgx.Tx, d *core.Deps, ownerID, txID string, twd, fee float64, to rates.Conversion) ([]func(), error) {
	old, err := lockOne(ctx, tx, ownerID, txID)
	if err != nil {
		return nil, err
	}
	if old == nil {
		return nil, pgx.ErrNoRows
	}
	next := change{
		kind: old.Type, date: old.Date, categoryID: deText(old.CategoryID), accountID: deText(old.AccountID), note: deText(old.Note),
		exclude: deInt(old.ExcludeFromStats) != 0, money: to, twd: twd, fee: fee,
	}
	now := httpapi.NextVersion(d.NowMS(), deInt(old.UpdatedAt))
	if err := dbq.New(tx).TransactionsUpdate(ctx, dbq.TransactionsUpdateParams{
		Type: next.kind, TwdAmount: twd, Currency: to.Currency, OriginalAmount: to.OriginalAmount, FxRate: to.FxRate, Date: next.date,
		CategoryID: optional(next.categoryID), AccountID: optional(next.accountID), Note: next.note, ExcludeFromStats: flag(next.exclude),
		NoteAiModified: old.NoteAiModified, PreAiNote: old.PreAiNote, NowMs: now, ID: txID, UserID: ownerID,
	}); err != nil {
		return nil, err
	}
	after, err := syncFee(ctx, tx, d, UpdateInput{OwnerID: ownerID, TxID: txID}, deText(old.LinkedID), next, now)
	if err != nil {
		return nil, err
	}
	rows, err := eventRows(ctx, tx, ownerID, []string{txID})
	if err != nil {
		return nil, err
	}
	notify, err := emitAll(ctx, tx, d, ownerID, webhooks.TransactionUpdated, rows)
	return append(after, notify), err
}
