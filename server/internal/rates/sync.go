package rates

import (
	"context"
	"errors"
	"maps"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// lockDomain 是修改匯率時使用的鎖。
const lockDomain = "exchange-rates"

// Synced 是自動更新匯率的結果。
type Synced struct {
	At          int64    // 開始更新的時間（毫秒）
	Updated     int      // 更新了幾種外幣
	Unsupported []string // 匯率服務沒有的幣別
}

var errNeedGlobal = errors.New("共用快取沒有需要的匯率")

// Sync 對應 syncExchangeRatesFromGlobalAPI：更新使用者已有的幣別與 requested，
// 手動輸入的匯率也會被取代。requested 看不懂的內容會略過。
//
// Node 沒有規定既有幣別的先後，這裡依代碼排序，只影響不支援幣別的列出順序。
func (s *Service) Sync(ctx context.Context, ownerID string, requested []string) (Synced, error) {
	now := s.d.NowMS()
	out, err := s.write(ctx, ownerID, requested, now, nil, false)
	if errors.Is(err, errNeedGlobal) {
		// 先結束交易才連線。拿到匯率後重新上鎖，使用者這段時間的修改才不會遺漏。
		out, err = s.write(ctx, ownerID, requested, now, s.fetchGlobal(ctx), true)
	}
	return out, err
}

func (s *Service) write(ctx context.Context, ownerID string, requested []string, now int64, global any, fetched bool) (Synced, error) {
	cached := s.Snapshot()
	var out Synced
	var fresh map[string]Cached
	err := s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		out, fresh = Synced{At: now}, map[string]Cached{} // 交易重跑時從頭計算
		if err := store.LockOwner(ctx, tx, lockDomain, ownerID); err != nil {
			return err
		}
		existing, err := Load(ctx, tx, ownerID)
		if err != nil {
			return err
		}
		targets := slices.Sorted(maps.Keys(existing))
		for _, code := range requested {
			if currency := money.ParseCurrency(code); currency != "" && !slices.Contains(targets, currency) {
				targets = append(targets, currency)
			}
		}
		currencies, values := []string{"TWD"}, []string{"1"}
		for _, currency := range targets {
			if currency == "TWD" {
				continue
			}
			rate := cached[currency].Rate
			if rate == "" {
				if !fetched {
					return errNeedGlobal
				}
				if rate, err = inverse(global, currency); err != nil {
					return err
				}
				if rate == "" {
					out.Unsupported = append(out.Unsupported, currency)
					continue
				}
				fresh[currency] = Cached{rate, now}
			}
			currencies, values = append(currencies, currency), append(values, rate)
		}
		out.Updated = len(currencies) - 1
		q := dbq.New(tx)
		if err := q.RatesUpsert(ctx, dbq.RatesUpsertParams{UserID: ownerID, UpdatedAt: now, Currencies: currencies, Rates: values}); err != nil {
			return err
		}
		return q.RatesMarkSynced(ctx, dbq.RatesMarkSyncedParams{UserID: ownerID, SyncedAt: now})
	})
	if err != nil {
		return Synced{}, err
	}
	s.remember(fresh)
	return out, nil
}
