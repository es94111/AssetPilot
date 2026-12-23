package mcpserver

import (
	"context"
	"encoding/json/jsontext"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/ledger"
)

const idempotencyTTL = 24 * time.Hour

// errRaced 代表同一個冪等鍵剛被另一個程式用掉。過渡期 Node 不拿鎖，只有它會造成這種情況。
var errRaced = errors.New("冪等鍵已被使用")

// receipt 是一次寫入的結果，data 會存起來給重送的請求使用。
type receipt struct {
	data     any
	id       string
	linkedID string
}

// once 執行一次寫入。帶有冪等鍵時，24 小時內重送會拿到第一次的結果，replayed 為 true，不再寫入。
//
// lock 取得擁有者的鎖之後才檢查冪等鍵，所以同時送出的請求只有一個會寫入。寫入與冪等鍵在同一個交易，
// 不會只成功一半。資料庫的唯一索引是最後一道防線：撞到時整筆還原，改用先完成的結果。
//
// 呼叫前就要確認帳本權限，被移出帳本的人不能再讀回先前的結果。
func (c *caller) once(
	ctx context.Context, scope ledger.Scope, key string,
	lock func(context.Context, pgx.Tx, string) error, write func(pgx.Tx) (receipt, error),
) (data any, id string, replayed bool, err error) {
	attempt := func() error {
		return c.d.Store.InTx(ctx, func(tx pgx.Tx) error {
			data, id, replayed = nil, "", false // InTx 可能重跑
			if err := lock(ctx, tx, scope.OwnerID); err != nil {
				return err
			}
			q, now := dbq.New(tx), c.d.NowMS()
			var expired jsontext.Value // 過期的紀錄不會被清掉，仍占用這個鍵
			if key != "" {
				stored, err := q.MCPStoredResponse(ctx, dbq.MCPStoredResponseParams{CredentialID: c.who.ID, LedgerID: scope.LedgerID, IdempotencyKey: key})
				switch {
				case errors.Is(err, pgx.ErrNoRows):
				case err != nil:
					return err
				case stored.ExpiresAt > now:
					data, replayed = jsontext.Value(stored.ResponseJson), true
					return nil
				default:
					expired = jsontext.Value(stored.ResponseJson)
				}
			}
			done, err := write(tx)
			if err != nil {
				return err
			}
			data, id = done.data, done.id
			switch {
			case key == "":
				return nil
			case expired != nil:
				// Node 會新增交易，但回傳過期的那一筆結果。先照原樣，見回報。
				data = expired
				return nil
			}
			text, err := encode(done.data)
			if err != nil {
				return err
			}
			n, err := q.MCPStoreResponse(ctx, dbq.MCPStoreResponseParams{
				ID: ids.New(), CredentialID: c.who.ID, LedgerID: scope.LedgerID, UserID: scope.OwnerID, IdempotencyKey: key,
				TransactionID: done.id, LinkedTransactionID: done.linkedID, ResponseJson: text,
				CreatedAt: now, ExpiresAt: now + idempotencyTTL.Milliseconds(),
			})
			if err == nil && n == 0 {
				return errRaced
			}
			return err
		})
	}
	if err = attempt(); errors.Is(err, errRaced) {
		err = attempt() // 這次會讀到先完成的結果
	}
	return data, id, replayed, err
}
