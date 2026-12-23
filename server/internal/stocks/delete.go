package stocks

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

var (
	ErrSyntheticTrade   = errors.New("股利合成交易必須透過刪除對應股利紀錄連動處理")
	ErrDayTradeCoverage = errors.New("不可刪除現股當沖賣出的必要同日買進數量")
)

type NegativeHoldingError struct{ Date string }

func (e *NegativeHoldingError) Error() string {
	return "刪除會造成 " + e.Date + " 持有量為負"
}

// dividendTrade 是 FromDividend 的 SQL 寫法：由股利產生的買進不能直接刪除，也不能當成當沖的現款買進。
const dividendTrade = `(COALESCE(linked_dividend_id,'')<>'' OR (type='buy' AND COALESCE(price,0)=0))`

type transactor interface {
	InTx(context.Context, func(pgx.Tx) error) error
}

// DeleteTransactions handles either one ID or a whole batch for the authenticated
// ledger owner. Missing, duplicate and other owners' IDs never increase the count.
func DeleteTransactions(ctx context.Context, s transactor, ownerID string, ids []string) (int64, error) {
	var deleted int64
	err := s.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, "stocks", ownerID); err != nil {
			return err
		}
		var err error
		deleted, err = deleteLocked(ctx, tx, ownerID, ids)
		return err
	})
	if err != nil {
		return 0, err
	}
	return deleted, nil
}

func deleteLocked(ctx context.Context, tx pgx.Tx, owner string, ids []string) (int64, error) {
	rows, err := tx.Query(ctx, `SELECT id, stock_id, `+dividendTrade+`
        FROM stock_transactions WHERE user_id=$1 AND id=ANY($2::text[]) ORDER BY id FOR UPDATE`, owner, ids)
	if err != nil {
		return 0, err
	}
	var owned, stockIDs []string
	var id, stockID string
	var protected bool
	_, err = pgx.ForEachRow(rows, []any{&id, &stockID, &protected}, func() error {
		if protected {
			return ErrSyntheticTrade
		}
		owned = append(owned, id)
		stockIDs = append(stockIDs, stockID)
		return nil
	})
	if err != nil || len(owned) == 0 {
		return 0, err
	}

	// A tagged sale requires enough cash buys in the same account that day.
	var uncovered bool
	err = tx.QueryRow(ctx, `SELECT EXISTS (
        SELECT 1 FROM stock_transactions
        WHERE user_id=$1 AND NOT (id=ANY($2::text[]))
          AND (stock_id,date,account_id) IN (
            SELECT stock_id,date,COALESCE(account_id,'') FROM stock_transactions
            WHERE user_id=$1 AND id=ANY($2::text[])
          )
        GROUP BY stock_id,date,account_id
        HAVING bool_or(type='sell' AND day_trade=1)
           AND SUM(CASE WHEN type='sell' THEN -shares
                        WHEN type='buy' AND NOT `+dividendTrade+` THEN shares ELSE 0 END) < 0
    )`, owner, owned).Scan(&uncovered)
	if err != nil {
		return 0, err
	}
	if uncovered {
		return 0, ErrDayTradeCoverage
	}

	conflict, err := FindWorsenedHolding(ctx, tx, owner, stockIDs, owned, nil)
	if err != nil {
		return 0, err
	}
	if conflict != nil {
		return 0, &NegativeHoldingError{Date: conflict.Date}
	}
	tag, err := tx.Exec(ctx, "DELETE FROM stock_transactions WHERE user_id=$1 AND id=ANY($2::text[])", owner, owned)
	return tag.RowsAffected(), err
}
