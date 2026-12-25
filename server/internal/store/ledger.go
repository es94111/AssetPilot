package store

import (
	"context"
	"errors"
	"strings"

	"github.com/jackc/pgx/v5"
)

// LedgerOwnerPrefix 是共用帳本資料擁有者（data_owner_id）的開頭，其餘的擁有者都是使用者。
const LedgerOwnerPrefix = "ledger-data:"

// ErrLedgerGone 代表請求處理到一半時，共用帳本已經被擁有者刪除。httpapi 會回 404。
var ErrLedgerGone = errors.New("共用帳本已經刪除")

// HoldOwner 在寫入屬於 ownerID 的資料以前呼叫。共用帳本已經刪除時回傳 ErrLedgerGone，
// 還在時保證這個交易結束以前不會被刪除，所以不會留下沒有帳本的資料。不影響其他人寫入。
//
// 資料表用 user_id 記擁有者，沒有外鍵可以擋。LockOwner 已經包含這一步，沒有用到 LockOwner 的寫入才要自己呼叫。
func HoldOwner(ctx context.Context, tx pgx.Tx, ownerID string) error {
	if !strings.HasPrefix(ownerID, LedgerOwnerPrefix) {
		return nil
	}
	return hold(tx.QueryRow(ctx, "SELECT 1 FROM financial_ledgers WHERE data_owner_id = $1 FOR KEY SHARE", ownerID))
}

// HoldLedger 和 HoldOwner 相同，用在記下帳本識別碼的資料，例如報表排程。個人帳本與沒有指定帳本時不檢查。
func HoldLedger(ctx context.Context, tx pgx.Tx, ledgerID string) error {
	if ledgerID == "" || strings.HasPrefix(ledgerID, "personal:") {
		return nil
	}
	return hold(tx.QueryRow(ctx, "SELECT 1 FROM financial_ledgers WHERE id = $1 FOR KEY SHARE", ledgerID))
}

func hold(row pgx.Row) error {
	var one int
	err := row.Scan(&one)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrLedgerGone
	}
	return err
}
