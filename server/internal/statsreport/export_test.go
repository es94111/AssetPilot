package statsreport

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// BuildNode 讀取同一批資料，排成 Node 的舊版面，給對照測試使用。
// 舊信的日報與週報列出本月的分類，每一種都列出最近八筆而且包含轉帳，新的信不是這樣，所以另外查詢。
func (s *Service) BuildNode(ctx context.Context, ownerID, freq, timezone, name, address string, now time.Time) (Email, error) {
	c, err := newCalendar(freq, timezone, now)
	if err != nil {
		return Email{}, err
	}
	var f figures
	if err := s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) (err error) {
		if f, err = load(ctx, tx, ownerID, c); err != nil {
			return err
		}
		if c.kind == weekly {
			if f.categories, err = monthCategories(ctx, tx, ownerID, c.month); err != nil {
				return err
			}
		}
		f.categories = f.categories[:min(len(f.categories), topCount)]
		rows, err := tx.Query(ctx, `SELECT t.type, t.amount, t.date, COALESCE(t.note, '')::text, COALESCE(c.name, '')::text
			FROM transactions t LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
			WHERE t.user_id = $1 AND t.date >= $2 AND t.date <= $3 AND t.exclude_from_stats = 0
			ORDER BY t.date DESC, t.created_at DESC LIMIT 8`, ownerID, c.period.start, c.period.end)
		if err != nil {
			return err
		}
		f.recent, err = pgx.CollectRows(rows, pgx.RowToStructByPos[dbq.StatsReportRecentRow])
		return err
	}); err != nil {
		return Email{}, err
	}
	r, err := assembleNode(c, f)
	if err != nil {
		return Email{}, err
	}
	return Email{Subject: r.nodeSubject(), HTML: r.nodeHTML(name, address)}, nil
}

// assembleNode 和 assemble 相同，但是照 Node 把沒有股價的股票也算進成本，市值當成 0。新的信不算這些，見 summarize。
func assembleNode(c calendar, f figures) (report, error) {
	r, err := assemble(c, f)
	if err != nil {
		return r, err
	}
	list, err := positions(f.stocks, f.trades, f.dividends, f.rates)
	for i := range list {
		list[i].priced = true
	}
	r.stock = summarize(list)
	return r, err
}
