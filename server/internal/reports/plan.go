package reports

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// NodePlan 讓查詢每次都依實際的參數規劃，和 Node 的寫法相同。
//
// 有些查詢沒有完整指定先後，例如同一天的交易，順序取決於 PostgreSQL 用哪個索引讀取。
// pgx 平常會保留預先準備的查詢，執行幾次後 PostgreSQL 可能改用不看參數的計畫，
// 金額相同的分類就會忽然換位置，也和 Node 不同。
func NodePlan(db dbq.DBTX) dbq.DBTX { return nodePlan{db} }

type nodePlan struct{ dbq.DBTX }

func (p nodePlan) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	return p.DBTX.Query(ctx, sql, append([]any{pgx.QueryExecModeCacheDescribe}, args...)...)
}
