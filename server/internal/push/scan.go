package push

import (
	"context"
	"time"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/budgets"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// scan 對應 scanPushEvents：找出這位使用者在當地今天該收到的通知，只讀取資料。
// 已關閉的種類不查詢。
func scan(ctx context.Context, db dbq.DBTX, userID, timezone string, now time.Time) ([]Event, error) {
	q := dbq.New(db)
	allowed, err := preferences(ctx, q, userID)
	if err != nil {
		return nil, err
	}
	if !usertime.ValidZone(timezone) {
		timezone = usertime.Taipei
	}
	today, err := usertime.Today(now, timezone)
	if err != nil {
		return nil, err
	}
	var events []Event
	if allowed.BillDue {
		if events, err = dueBills(ctx, db, userID, today); err != nil {
			return nil, err
		}
	}
	if allowed.BudgetExceeded {
		month := today[:7]
		found, err := budgets.Exceeded(ctx, db, userID, month)
		if err != nil {
			return nil, err
		}
		for _, id := range found {
			events = append(events, budgetEvent(id, month))
		}
	}
	if allowed.Dividend {
		found, err := q.PushDividends(ctx, dbq.PushDividendsParams{UserID: userID, Date: today})
		if err != nil {
			return nil, err
		}
		for _, id := range found {
			events = append(events, dividendEvent(id))
		}
	}
	if allowed.Ledger {
		found, err := invitations(ctx, q, userID, now)
		if err != nil {
			return nil, err
		}
		events = append(events, found...)
	}
	return events, nil
}

// invitationQuiet 是同一個人再次邀請同一個信箱時，多久之後才再通知。
const invitationQuiet = 24 * time.Hour

// invitations 找出還沒有通知過的帳本邀請。
func invitations(ctx context.Context, q *dbq.Queries, userID string, now time.Time) ([]Event, error) {
	found, err := q.PushInvitations(ctx, dbq.PushInvitationsParams{UserID: userID, Now: now.UnixMilli(), QuietSince: now.Add(-invitationQuiet).UnixMilli()})
	if err != nil {
		return nil, err
	}
	events := make([]Event, len(found))
	for i, id := range found {
		events[i] = invitationEvent(id)
	}
	return events, nil
}

// dueBills 對應 loadBillDueCandidates 與 findDueBills：今天結帳而且這一期有消費的信用卡。
// 結帳日當天才看得到這一期的完整金額。
func dueBills(ctx context.Context, db dbq.DBTX, userID, today string) ([]Event, error) {
	cards, err := dbq.New(db).PushCards(ctx, userID)
	if err != nil {
		return nil, err
	}
	var events []Event
	for _, card := range cards {
		category := ""
		if card.Category != nil {
			category = *card.Category
		}
		if category == "" && card.AccountType != nil {
			category = accounts.CategoryFromType(*card.AccountType)
		}
		cycle, ok := accounts.StatementCycle(card.StatementClosingDay, today)
		if category != accounts.CreditCard || !ok || cycle.End != today {
			continue
		}
		currency := ""
		if card.Currency != nil {
			currency = *card.Currency
		}
		spent, err := accounts.CycleSpending(ctx, db, userID, card.ID, currency, cycle)
		if err != nil {
			return nil, err
		}
		if spent > 0 {
			events = append(events, billDueEvent(card.ID, cycle.End))
		}
	}
	return events, nil
}
