package push

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// maxSubscriptions 對應 MAX_PUSH_SUBSCRIPTIONS，是每人啟用中的裝置上限。
const maxSubscriptions = 20

// 可以個別開關的通知種類，也是 web_push_send_log.category 的值。
const (
	billDue        = "bill_due"
	budgetExceeded = "budget_exceeded"
	dividend       = "dividend"
	ledgerNews     = "ledger" // 共用帳本：有人邀請我、有人加入。Node 沒有，不存進 web_push_send_log，見 claim
)

var categories = []string{billDue, budgetExceeded, dividend, ledgerNews}

// Preferences 對應 PushPreferences，沒有設定過的種類視為開啟。
type Preferences struct {
	BillDue        bool `json:"bill_due"`
	BudgetExceeded bool `json:"budget_exceeded"`
	Dividend       bool `json:"dividend"`
	Ledger         bool `json:"ledger"`
}

func (p Preferences) allows(category string) bool {
	switch category {
	case billDue:
		return p.BillDue
	case budgetExceeded:
		return p.BudgetExceeded
	case dividend:
		return p.Dividend
	case ledgerNews:
		return p.Ledger
	}
	return false // 新增種類時要在這裡加開關，不能沿用別種的
}

// preferences 對應 getUserPushPreferences。
func preferences(ctx context.Context, q *dbq.Queries, userID string) (Preferences, error) {
	row, err := q.PushPreferences(ctx, userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return Preferences{true, true, true, true}, nil
	}
	return Preferences{row.PushBillDue != 0, row.PushBudgetExceeded != 0, row.PushDividend != 0, row.PushLedger != 0}, err
}

// setPreferences 對應 setUserPushPreference，一次寫入所有要改的種類。
func (s *Service) setPreferences(ctx context.Context, userID string, changes map[string]bool) (Preferences, error) {
	value := func(category string) *int64 {
		enabled, ok := changes[category]
		if !ok {
			return nil
		}
		v := int64(0)
		if enabled {
			v = 1
		}
		return &v
	}
	row, err := dbq.New(s.d.Store.Pool).PushSetPreferences(ctx, dbq.PushSetPreferencesParams{
		UserID: userID, Now: s.d.NowMS(), BillDue: value(billDue), BudgetExceeded: value(budgetExceeded), Dividend: value(dividend), Ledger: value(ledgerNews),
	})
	return Preferences{row.PushBillDue != 0, row.PushBudgetExceeded != 0, row.PushDividend != 0, row.PushLedger != 0}, err
}

// save 對應 savePushSubscription：新增訂閱，同一個端點重送時改為更新。
//
// 端點原本屬於別人時改綁到目前的使用者，前一位使用者的通知才不會繼續送到這台裝置。
// hold 再確認一次登入仍有效，見 auth.HoldLogin。
func (s *Service) save(ctx context.Context, hold func(context.Context, pgx.Tx) error, userID string, sub subscription, userAgent string) (id string, created bool, err error) {
	userAgent = textx.Slice(userAgent, 300)
	err = s.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q, now := dbq.New(tx), s.d.NowMS()
		if err := q.PushLockSubscriptions(ctx, userID); err != nil {
			return err
		}
		if err := hold(ctx, tx); err != nil {
			return err
		}
		// 鎖是每人一把，兩個人仍可能同時登記同一個端點。後到的會等前一個提交，再回頭改用更新。
		for range 3 {
			existing, err := q.PushFindEndpoint(ctx, sub.endpoint)
			found := err == nil
			if err != nil && !errors.Is(err, pgx.ErrNoRows) {
				return err
			}
			if !found || existing.UserID != userID || (existing.DisabledAt != nil && *existing.DisabledAt != 0) {
				active, err := q.PushCountActive(ctx, userID)
				if err != nil {
					return err
				}
				if active >= maxSubscriptions {
					return invalid(fmt.Sprintf("訂閱裝置數已達上限（%d）", maxSubscriptions))
				}
			}
			if found {
				id, created = existing.ID, false
				return q.PushReassign(ctx, dbq.PushReassignParams{
					ID: id, UserID: userID, P256dh: sub.p256dh, Auth: sub.auth, UserAgent: userAgent, Now: now,
				})
			}
			id, created = ids.New(), true
			inserted, err := q.PushInsert(ctx, dbq.PushInsertParams{
				ID: id, UserID: userID, Endpoint: sub.endpoint, P256dh: sub.p256dh, Auth: sub.auth, UserAgent: userAgent, Now: now,
			})
			if err != nil || inserted == 1 {
				return err
			}
		}
		return errors.New("推播端點一直被其他請求變更")
	})
	return id, created, err
}

// RemoveAll 刪除一個人所有瀏覽器與手機的推播，回傳筆數。呼叫前要先鎖住使用者（FOR UPDATE），見 auth.HoldUser。
func RemoveAll(ctx context.Context, tx pgx.Tx, userID string) (int64, error) {
	q := dbq.New(tx)
	phones, err := q.PushDeviceRemoveAll(ctx, userID)
	if err != nil {
		return 0, err
	}
	browsers, err := q.PushRemoveAll(ctx, userID)
	return phones + browsers, err
}

type device struct {
	ID            string `json:"id"`
	EndpointHost  string `json:"endpointHost"`
	UserAgent     string `json:"userAgent"`
	CreatedAt     int64  `json:"createdAt"`
	LastSuccessAt *int64 `json:"lastSuccessAt"`
	FailureCount  int64  `json:"failureCount"`
	Disabled      bool   `json:"disabled"`
	IsCurrent     bool   `json:"isCurrent"`
}

// devices 對應 listPushSubscriptions。只列出端點的網域，完整端點就是可以用來推播的憑證。
func (s *Service) devices(ctx context.Context, userID, current string) ([]device, error) {
	rows, err := dbq.New(s.d.Store.Pool).PushList(ctx, userID)
	if err != nil {
		return nil, err
	}
	out := make([]device, len(rows))
	for i, row := range rows {
		to, _ := parseEndpoint(row.Endpoint) // 看不懂的端點留空
		out[i] = device{
			ID: row.ID, EndpointHost: to.host, UserAgent: row.UserAgent, CreatedAt: row.CreatedAt, FailureCount: row.FailureCount,
			Disabled:  row.DisabledAt != nil && *row.DisabledAt != 0,
			IsCurrent: current != "" && row.Endpoint == current,
		}
		if row.LastSuccessAt != nil && *row.LastSuccessAt != 0 {
			out[i].LastSuccessAt = row.LastSuccessAt
		}
	}
	return out, nil
}
