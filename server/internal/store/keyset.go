package store

import (
	"context"
	"errors"
	"fmt"
	"iter"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"
)

// Querier 是連線池、交易或單一連線都有的查詢方法。
type Querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
}

// Keyset 對應 KeysetPageOptions。排序欄位的組合必須唯一，最後一欄通常是 id。
type Keyset[T any] struct {
	Columns  []string // 比對游標用的 SQL 運算式
	OrderBy  []string // 排序用的 SQL 運算式，順序和 Columns 相同
	Desc     bool     // 所有欄位使用同一個方向
	PageSize int      // 0 表示 1000
	Row      pgx.RowToFunc[T]
	Cursor   func(T) []any // 取出一列的 Columns 值
}

// KeysetPages 對應 queryAllInKeysetPages，分頁讀取大量資料，不用 OFFSET。
//
// baseSQL 的參數寫成 $1、$2…，而且必須以 WHERE 條件結尾，後面會接 AND、ORDER BY 和 LIMIT。
// 每一頁讀完才交給呼叫端，處理期間不占用連線。出錯時最後一次迭代會帶著 error。
func KeysetPages[T any](ctx context.Context, db Querier, baseSQL string, args []any, page Keyset[T]) iter.Seq2[T, error] {
	return func(yield func(T, error) bool) {
		var none T
		size := page.PageSize
		if size == 0 {
			size = 1000
		}
		if size < 0 {
			yield(none, errors.New("pageSize must be a positive safe integer"))
			return
		}
		if len(page.Columns) == 0 || len(page.OrderBy) != len(page.Columns) {
			yield(none, errors.New("cursorColumns and orderBy must contain the same non-zero number of expressions"))
			return
		}
		direction, after := " ASC", ">"
		if page.Desc {
			direction, after = " DESC", "<"
		}
		order := " ORDER BY " + strings.Join(page.OrderBy, direction+", ") + direction
		var cursor []any
		for {
			seek := ""
			if cursor != nil {
				marks := make([]string, len(cursor))
				for i := range marks {
					marks[i] = fmt.Sprintf("$%d", len(args)+i+1)
				}
				seek = fmt.Sprintf(" AND (%s) %s (%s)", strings.Join(page.Columns, ", "), after, strings.Join(marks, ", "))
			}
			sql := fmt.Sprintf("%s%s%s LIMIT $%d", baseSQL, seek, order, len(args)+len(cursor)+1)
			rows, err := db.Query(ctx, sql, slices.Concat(args, cursor, []any{size})...)
			if err != nil {
				yield(none, err)
				return
			}
			batch, err := pgx.CollectRows(rows, page.Row)
			if err != nil {
				yield(none, err)
				return
			}
			if len(batch) == 0 {
				return
			}
			cursor = page.Cursor(batch[len(batch)-1])
			for _, row := range batch {
				if !yield(row, nil) {
					return
				}
			}
			if len(batch) < size {
				return
			}
		}
	}
}
