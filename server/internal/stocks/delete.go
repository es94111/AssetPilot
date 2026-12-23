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

// Match isProtectedSyntheticTransaction, including JavaScript trimStart whitespace.
// A dividend lot neither permits a direct deletion nor covers a day trade.
const syntheticTrade = `ltrim(COALESCE(note, ''), U&'\0009\000A\000B\000C\000D\0020\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF')
    LIKE ANY (ARRAY['[DRIP] 股利再投資%', '[SYNTH] 股票股利%', '股票股利配發%'])`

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
	rows, err := tx.Query(ctx, `SELECT id, stock_id, `+syntheticTrade+`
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
                        WHEN type='buy' AND price>0 AND COALESCE(linked_dividend_id,'')=''
                          AND NOT (`+syntheticTrade+`) THEN shares ELSE 0 END) < 0
    )`, owner, owned).Scan(&uncovered)
	if err != nil {
		return 0, err
	}
	if uncovered {
		return 0, ErrDayTradeCoverage
	}

	// Group before accumulating, so intraday ordering and floating-point
	// rounding cannot affect a closing position.
	var date string
	err = tx.QueryRow(ctx, `WITH daily AS (
        SELECT stock_id,date,SUM(CASE WHEN type='buy' THEN shares ELSE -shares END) AS delta
        FROM stock_transactions
        WHERE user_id=$1 AND stock_id=ANY($2::text[]) AND NOT (id=ANY($3::text[]))
        GROUP BY stock_id,date
    ), holdings AS (
        SELECT date,SUM(delta) OVER (PARTITION BY stock_id ORDER BY date) AS balance FROM daily
    )
    SELECT date FROM holdings WHERE balance<0 ORDER BY date LIMIT 1`, owner, stockIDs, owned).Scan(&date)
	if err == nil {
		return 0, &NegativeHoldingError{Date: date}
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return 0, err
	}
	tag, err := tx.Exec(ctx, "DELETE FROM stock_transactions WHERE user_id=$1 AND id=ANY($2::text[])", owner, owned)
	return tag.RowsAffected(), err
}
