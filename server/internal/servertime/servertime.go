// Package servertime 管理後台的伺服器時間偏移與 NTP 校時，對應 lib/serverTime.ts 與 lib/ntp.ts。
//
// 偏移只影響這組 API 顯示的「生效時間」。Node 的其他功能都使用真實時間，
// 所以不要把偏移加進 core.Deps.Now，否則登入期限、排程和交易日期會和 Node 不同。
package servertime

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// maxOffsetMS 對應 MAX_SERVER_TIME_OFFSET_MS，前後 10 年。
const maxOffsetMS = 10 * 365 * 24 * 60 * 60 * 1000

var errTooFar = errors.New("偏移量超過 ±10 年上限")

// Service 整個程式共用一份，用 From 取得。
type Service struct {
	d       *core.Deps
	net     Network
	started time.Time
	uptime  func() time.Duration
}

func From(d *core.Deps) *Service { return core.Shared(d, New) }

func New(d *core.Deps) *Service {
	s := &Service{d: d, net: system{}}
	if d.Now != nil { // 只核對路由清單的測試沒有時鐘
		s.started = d.Now()
	}
	s.uptime = func() time.Duration { return d.Now().Sub(s.started) }
	substitute(s)
	return s
}

// Snapshot 對應 getServerTimeSnapshot。
type Snapshot struct {
	RealNow         int64  `json:"realNow"`
	RealNowISO      string `json:"realNowIso"`
	EffectiveNow    int64  `json:"effectiveNow"`
	EffectiveNowISO string `json:"effectiveNowIso"`
	OffsetMS        int64  `json:"offsetMs"`
}

func (s *Service) snapshot(offset int64) Snapshot {
	now := s.d.NowMS()
	return Snapshot{now, usertime.ISOMillis(now), now + offset, usertime.ISOMillis(now + offset), offset}
}

// Offset 對應 getServerTimeOffset。每次都讀資料庫，另一個程式剛改過的值也看得到。
func (s *Service) Offset(ctx context.Context) (int64, error) {
	offset, err := dbq.New(s.d.Store.Pool).ServerTimeOffset(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	return offset, err
}

// setOffset 對應 setServerTimeOffset。單一 UPDATE 直接蓋掉舊值，不需要先上鎖。
func (s *Service) setOffset(ctx context.Context, offset int64, by string) error {
	if offset > maxOffsetMS || offset < -maxOffsetMS {
		return errTooFar
	}
	return dbq.New(s.d.Store.Pool).ServerTimeSetOffset(ctx, dbq.ServerTimeSetOffsetParams{OffsetMs: offset, NowMs: s.d.NowMS(), UpdatedBy: by})
}

// Register 登記伺服器時間的 API，屬於 admin 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	s := From(d)
	rt.API("admin", "GET /api/admin/server-time", d.Access.Admin(s.get))
	rt.API("admin", "PUT /api/admin/server-time", d.Access.Admin(s.put))
	rt.API("admin", "POST /api/admin/server-time/ntp-sync", d.Access.Admin(s.sync))
}
