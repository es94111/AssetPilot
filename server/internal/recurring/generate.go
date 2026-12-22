package recurring

import (
	"context"
	"crypto/rand"
	"encoding/hex"

	"github.com/jackc/pgx/v5"
)

type transactor interface {
	InTx(context.Context, func(pgx.Tx) error) error
}

// GenerateOne 補齊一筆固定收支到 today 為止的交易，回傳新增筆數。
//
// 資料表沒有唯一索引可擋重複，因此先鎖住 recurring 那一列，
// 再「重新讀取」last_generated。後到的請求會等前一個做完，
// 並看到更新後的日期，自然不會再產生一次。
//
// 這是示範骨架：正式移植還要補外幣、手續費獨立交易與分類／帳戶檢查。
func GenerateOne(ctx context.Context, s transactor, id, today string, nowMS int64) (int, error) {
	count := 0
	err := s.InTx(ctx, func(tx pgx.Tx) error {
		count = 0 // 整段可能重跑
		var userID, typ, freq, start string
		var last *string
		var amount string
		err := tx.QueryRow(ctx, `
			SELECT user_id, type, amount::text, frequency, start_date, last_generated
			  FROM recurring
			 WHERE id = $1 AND is_active = 1 AND needs_attention = 0
			   FOR UPDATE`, id).Scan(&userID, &typ, &amount, &freq, &start, &last)
		if err != nil {
			return err
		}
		next := start
		if last != nil && *last != "" {
			next = NextDate(*last, freq)
		}
		for next != "" && next <= today {
			if _, err := tx.Exec(ctx, `
				INSERT INTO transactions (id, user_id, type, amount, date,
				  source_recurring_id, scheduled_date, created_at, updated_at)
				VALUES ($1, $2, $3, $4::numeric, $5, $6, $5, $7, $7)`,
				NewID(), userID, typ, amount, next, id, nowMS); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx,
				`UPDATE recurring SET last_generated = $1, updated_at = $2 WHERE id = $3`,
				next, nowMS, id); err != nil {
				return err
			}
			count++
			next = NextDate(next, freq)
		}
		return nil
	})
	return count, err
}

// NewID 對應 uid()：去掉連字號的 UUID v4，全小寫。
func NewID() string {
	var b [16]byte
	rand.Read(b[:])
	b[6], b[8] = b[6]&0x0f|0x40, b[8]&0x3f|0x80
	return hex.EncodeToString(b[:])
}
