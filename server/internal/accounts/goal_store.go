package accounts

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"math"
	"slices"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"
	"golang.org/x/text/collate"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/spending"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// maxTargetAmount 是目標金額與還款計畫本金的上限。
const maxTargetAmount = 1_000_000_000

// GoalRequest 對應 SavingsGoalRequest。AccountID 與 CategoryID 最多只有一個，沒有綁定時是空字串，
// 可以直接寫進資料庫。
type GoalRequest struct {
	Name         string
	TargetAmount float64
	TargetDate   string
	AccountID    string
	CategoryID   string
}

// ParseGoalRequest 對應 parseSavingsGoalRequest。輸入不合規則時回傳 400 的 httpapi.RejectError，
// 內容含 error、code（ValidationError）與 field，和 /api/goals 的回應相同。
// 帳戶和分類是否存在由呼叫端檢查。
func ParseGoalRequest(body jsin.Body) (GoalRequest, error) {
	name, err := planName(body["name"], "目標名稱")
	if err != nil {
		return GoalRequest{}, err
	}
	amount, ok := wholeNumber(body["targetAmount"], maxTargetAmount)
	if !ok {
		return GoalRequest{}, invalid("targetAmount", fmt.Sprintf("目標金額必須為 1–%d 的正整數", maxTargetAmount))
	}
	date, ok := body["targetDate"].(string)
	if !ok || !validGoalDate(date) {
		return GoalRequest{}, invalid("targetDate", "目標日期格式無效（需為 YYYY-MM-DD）")
	}
	in := GoalRequest{name, amount, date, truthyText(body["accountId"]), truthyText(body["categoryId"])}
	if in.AccountID != "" && in.CategoryID != "" {
		return GoalRequest{}, invalid("categoryId", "綁定帳戶與分類僅能擇一")
	}
	return in, nil
}

func planName(v any, label string) (string, error) {
	if v == nil {
		v = ""
	}
	name := textx.Trim(text(v))
	if name == "" {
		return "", invalid("name", label+"為必填")
	}
	if textx.Len(name) > 60 {
		return "", invalid("name", label+"不得超過 60 字")
	}
	return name, nil
}

func wholeNumber(v any, most float64) (float64, bool) {
	n := jsin.Number(v)
	return n, n >= 1 && n <= most && n == math.Trunc(n)
}

// validGoalDate 對應 isValidGoalDate。西元 1 至 99 年也有效，和 usertime.ValidDate 不同。
func validGoalDate(s string) bool {
	_, err := goalDate(s)
	return err == nil && s != "0000-02-29" // Node 用 1900 年判斷閏年
}

// ListGoals 對應 listSavingsGoals，依建立時間排序。
func ListGoals(ctx context.Context, db dbq.DBTX, ownerID string) ([]dbq.SavingsGoal, error) {
	return dbq.New(db).AccountsGoalList(ctx, ownerID)
}

// FindGoal 對應 findSavingsGoalRow。找不到或屬於別人時第二個值為 false。
func FindGoal(ctx context.Context, db dbq.DBTX, ownerID, id string) (dbq.SavingsGoal, bool, error) {
	goal, err := dbq.New(db).AccountsGoalGet(ctx, dbq.AccountsGoalGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return goal, false, nil
	}
	return goal, err == nil, err
}

// GoalView 對應 SavingsGoalView，是儲蓄目標的 API 回應。
type GoalView struct {
	GoalProgress
	ID         string  `json:"id"`
	Name       string  `json:"name"`
	StartDate  string  `json:"startDate"`
	AccountID  *string `json:"accountId"`
	CategoryID *string `json:"categoryId"`
	CreatedAt  int64   `json:"createdAt"`
	UpdatedAt  int64   `json:"updatedAt"`
	// SavedAtStart 是設定目標那天結束時已經有多少，算法和 ContributedAmount 相同。沒有綁定或帳戶不在時是 null。
	// ProjectedCompletionDate 仍和 Node 一樣把原有的餘額算進速度，新介面用這個欄位自己算。
	SavedAtStart *float64 `json:"savedAtStart"`
}

// ViewGoal 對應 buildSavingsGoalView，另外加上 SavedAtStart。today 是使用者當地的日期。
func ViewGoal(ctx context.Context, db dbq.DBTX, ownerID string, goal dbq.SavingsGoal, today string) (GoalView, error) {
	view, err := viewGoal(ctx, db, ownerID, goal, today)
	if err == nil {
		view.SavedAtStart, err = savedAtStart(ctx, db, ownerID, goal, today)
	}
	return view, err
}

// GoalSaved 是到 date 為止存了多少，和 ViewGoal 的 ContributedAmount 相同，不必算出其他進度。
func GoalSaved(ctx context.Context, db dbq.DBTX, ownerID string, goal dbq.SavingsGoal, date string) (float64, error) {
	saved, err := contributed(ctx, db, ownerID, goal, date)
	if err != nil {
		return 0, err
	}
	n, err := saved.Float64()
	return max(0, n), err
}

func savedAtStart(ctx context.Context, db dbq.DBTX, ownerID string, goal dbq.SavingsGoal, today string) (*float64, error) {
	if id := deref(goal.AccountID); id != "" {
		saved, err := accountSavings(ctx, db, ownerID, id, min(goal.StartDate, today)) // 換時區後，起算日可能是明天
		if err != nil || saved == nil {
			return nil, err
		}
		n, err := saved.Float64()
		return &n, err
	}
	if deref(goal.CategoryID) != "" {
		return new(float64), nil // 分類只算起算日起的支出
	}
	return nil, nil
}

func viewGoal(ctx context.Context, db dbq.DBTX, ownerID string, goal dbq.SavingsGoal, today string) (GoalView, error) {
	saved, err := contributed(ctx, db, ownerID, goal, today)
	if err != nil {
		return GoalView{}, err
	}
	target, err := new(apd.Decimal).SetFloat64(goal.TargetAmount)
	if err != nil {
		return GoalView{}, err
	}
	progress, err := ComputeGoalProgress(SavingsGoal{
		StartDate: goal.StartDate, TargetDate: goal.TargetDate, Today: today, TargetAmount: target, ContributedAmount: saved,
	})
	return GoalView{
		GoalProgress: progress, ID: goal.ID, Name: goal.Name, StartDate: goal.StartDate,
		AccountID: presence(goal.AccountID), CategoryID: presence(goal.CategoryID),
		CreatedAt: goal.CreatedAt, UpdatedAt: goal.UpdatedAt,
	}, err
}

// contributed 對應 getGoalContributedAmount，回傳台幣整數。綁定帳戶時是目前餘額，
// 綁定分類時是建立日起的支出，父分類包含子分類。
func contributed(ctx context.Context, db dbq.DBTX, ownerID string, goal dbq.SavingsGoal, today string) (*apd.Decimal, error) {
	if id := deref(goal.AccountID); id != "" {
		saved, err := accountSavings(ctx, db, ownerID, id, today)
		if saved == nil {
			saved = apd.New(0, 0)
		}
		return saved, err
	}
	id := deref(goal.CategoryID)
	if id == "" {
		return apd.New(0, 0), nil
	}
	spent, err := categorySpent(ctx, db, ownerID, id, goal.StartDate, today)
	if err != nil {
		return nil, err
	}
	return new(apd.Decimal).SetFloat64(money.JSRound(spent))
}

// categorySpent 是一段期間某一類的支出，照發票拆分，和預算、報表相同。分類已經刪除時是 0。
func categorySpent(ctx context.Context, db dbq.DBTX, ownerID, categoryID, from, to string) (float64, error) {
	spent, err := spending.Load(ctx, db, ownerID, from, to)
	if err != nil || !spent.Exists(categoryID) {
		return 0, err
	}
	return spent.Total(categoryID, "")
}

// accountSavings 是帳戶在 today 結束時的餘額，換成台幣整數，負的算 0。帳戶不存在時是 nil。
func accountSavings(ctx context.Context, db dbq.DBTX, ownerID, accountID, today string) (*apd.Decimal, error) {
	q, zero := dbq.New(db), apd.New(0, 0)
	account, err := q.AccountsGoalAccount(ctx, dbq.AccountsGoalAccountParams{ID: accountID, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	entries, err := q.AccountsGoalAccountEntries(ctx, dbq.AccountsGoalAccountEntriesParams{AccountID: accountID, UserID: ownerID, Today: today})
	if err != nil {
		return nil, err
	}
	currency := money.NormalizeCurrency(deref(account.Currency))
	rate, err := rates.Decimal(ctx, db, ownerID, currency)
	if err != nil {
		return nil, err
	}
	balance, err := new(apd.Decimal).SetFloat64(deref(account.InitialBalance))
	if err != nil {
		return nil, err
	}
	c := apd.MakeErrDecimal(money.Default)
	for _, e := range entries {
		same := money.NormalizeCurrency(e.Currency) == currency
		amount := e.Amount
		if same && e.OriginalAmount > 0 {
			amount = e.OriginalAmount
		}
		value, err := new(apd.Decimal).SetFloat64(amount)
		if err != nil {
			return nil, err
		}
		if !same && currency != "TWD" && rate.Sign() > 0 {
			c.Quo(value, value, rate)
			if err := c.Err(); err != nil {
				return nil, err
			}
			if value, err = money.RoundPlaces(value, 2); err != nil {
				return nil, err
			}
		}
		switch e.Type {
		case "income", "transfer_in":
			c.Add(balance, balance, value)
		case "expense", "transfer_out":
			c.Sub(balance, balance, value)
		}
	}
	if err := c.Err(); err != nil {
		return nil, err
	}
	if balance.Sign() <= 0 {
		return zero, nil
	}
	if balance, err = money.RoundPlaces(balance, 2); err != nil {
		return nil, err
	}
	c.Mul(balance, balance, rate)
	if err := c.Err(); err != nil {
		return nil, err
	}
	return money.RoundPlaces(balance, 0)
}

// GoalReminder 是儀表板上進度落後的提醒。
type GoalReminder struct {
	ID              string  `json:"id"`
	Name            string  `json:"name"`
	ProgressPercent float64 `json:"progressPercent"`
	ShortfallAmount float64 `json:"shortfallAmount"`
	DaysRemaining   int64   `json:"daysRemaining"`
	TargetDate      string  `json:"targetDate"`
	Overdue         bool    `json:"overdue"`
}

// GoalReminders 對應 listGoalReminders，只列出進度落後的目標，最多 limit 筆。儀表板用 3。
func GoalReminders(ctx context.Context, db dbq.DBTX, ownerID, today string, limit int) ([]GoalReminder, error) {
	goals, err := ListGoals(ctx, db, ownerID)
	if err != nil {
		return nil, err
	}
	views := make([]GoalView, len(goals))
	for i, goal := range goals {
		if views[i], err = viewGoal(ctx, db, ownerID, goal, today); err != nil {
			return nil, err
		}
	}
	return pickReminders(views, limit), nil
}

// pickReminders 對應 buildGoalReminders。逾期的在前，其餘依缺口由大到小，相同時依名稱。
func pickReminders(views []GoalView, limit int) []GoalReminder {
	out := []GoalReminder{}
	for _, v := range views {
		if v.Behind {
			out = append(out, GoalReminder{v.ID, v.Name, v.ProgressPercent, v.ShortfallAmount, v.DaysRemaining, v.TargetDate, v.Overdue})
		}
	}
	byName := collate.New(language.AmericanEnglish) // 正式環境的 Node 使用 en-US
	slices.SortStableFunc(out, func(a, b GoalReminder) int {
		if a.Overdue != b.Overdue {
			if a.Overdue {
				return -1
			}
			return 1
		}
		if n := cmp.Compare(b.ShortfallAmount, a.ShortfallAmount); n != 0 {
			return n
		}
		return byName.CompareString(a.Name, b.Name)
	})
	return out[:min(len(out), max(0, limit))]
}
