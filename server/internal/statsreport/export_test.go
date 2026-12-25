package statsreport

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
)

// BuildNode 讀取同一批資料，排成 Node 的舊版面，給對照測試使用。
// 舊信的日報與週報列出本月的分類，每一種都列出最近八筆，新的信不需要這些，所以另外查詢。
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
		f.recent, err = dbq.New(tx).StatsReportRecent(ctx, dbq.StatsReportRecentParams{UserID: ownerID, PeriodStart: c.period.start, PeriodEnd: c.period.end})
		return err
	}); err != nil {
		return Email{}, err
	}
	r, err := assemble(c, f)
	if err != nil {
		return Email{}, err
	}
	return Email{Subject: r.nodeSubject(), HTML: r.nodeHTML(name, address)}, nil
}
