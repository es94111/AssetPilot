package transactions

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// Recent 列出 month（YYYY-MM）最近的幾筆收支，挑選的規則和儀表板的最近交易相同，不含轉帳與不列入統計的交易。
//
// 每一列和交易清單相同，另外加上分類、父分類與帳戶的名稱，首頁不必再查一次。沒有的是 null。
func Recent(ctx context.Context, tx pgx.Tx, ownerID, month string, limit int) ([]map[string]any, error) {
	rows, err := tx.Query(ctx, `SELECT `+rowColumns+`,
			cat.name AS "categoryName", up.name AS "parentCategoryName", cat.color AS "categoryColor", acc.name AS "accountName"
			FROM transactions t
			LEFT JOIN recurring r ON r.id = t.source_recurring_id AND r.user_id = t.user_id
			LEFT JOIN categories cat ON cat.id = t.category_id AND cat.user_id = t.user_id
			LEFT JOIN categories up ON up.id = cat.parent_id AND up.user_id = t.user_id
			LEFT JOIN accounts acc ON acc.id = t.account_id AND acc.user_id = t.user_id
			WHERE t.user_id = $1 AND t.type IN ('income', 'expense') AND t.exclude_from_stats = 0 AND t.date LIKE $2::text || '%'
			ORDER BY t.date DESC, t.created_at DESC, t.id LIMIT $3`, ownerID, month, limit)
	if err != nil {
		return nil, err
	}
	out, err := pgx.CollectRows(rows, store.RowMap)
	if err != nil {
		return nil, err
	}
	return out, addFields(ctx, tx, ownerID, out, nil)
}
