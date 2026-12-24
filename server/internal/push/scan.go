package push

import (
	"context"
	"time"

	"github.com/es94111/AssetPilot/server/internal/accounts"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// scan 對應 scanPushEvents：找出這位使用者在當地今天該收到的通知，只讀取資料。
// 已關閉的種類不查詢。
func scan(ctx context.Context, q *dbq.Queries, userID, timezone string, now time.Time) ([]Event, error) {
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
		if events, err = dueBills(ctx, q, userID, today); err != nil {
			return nil, err
		}
	}
	if allowed.BudgetExceeded {
		month := today[:7]
		found, err := q.PushExceededBudgets(ctx, dbq.PushExceededBudgetsParams{UserID: userID, YearMonth: &month})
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
	return events, nil
}

// dueBills 對應 loadBillDueCandidates 與 findDueBills：今天結帳而且這一期有消費的信用卡。
// 結帳日當天才看得到這一期的完整金額。
func dueBills(ctx context.Context, q *dbq.Queries, userID, today string) ([]Event, error) {
	cards, err := q.PushCards(ctx, userID)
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
		spent, err := q.PushCardSpending(ctx, dbq.PushCardSpendingParams{UserID: userID, AccountID: &card.ID, FromDate: cycle.Start, ToDate: cycle.End})
		if err != nil {
			return nil, err
		}
		if money.Round2(spent) > 0 {
			events = append(events, billDueEvent(card.ID, cycle.End))
		}
	}
	return events, nil
}
