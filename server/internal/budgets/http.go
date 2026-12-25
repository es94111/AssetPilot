package budgets

import (
	"context"
	"errors"
	"math"
	"net/http"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const maxBody = 10 << 20 // 與入口的上限相同

type handlers struct{ d *core.Deps }

// Register 登記 /api/budgets 與 /api/goals，屬於 budgets 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h, a := handlers{d}, d.Access
	rt.API("budgets", "GET /api/budgets", a.User(h.list))
	rt.API("budgets", "POST /api/budgets", a.LedgerWrite(h.create))
	rt.API("budgets", "GET /api/budgets/{id}", a.User(h.get))
	rt.API("budgets", "PUT /api/budgets/{id}", a.LedgerWrite(h.update))
	rt.API("budgets", "DELETE /api/budgets/{id}", a.LedgerWrite(h.remove))
	rt.API("budgets", "GET /api/goals", a.User(h.listGoals))
	rt.API("budgets", "POST /api/goals", a.LedgerWrite(h.createGoal))
	rt.API("budgets", "GET /api/goals/{id}", a.User(h.getGoal))
	rt.API("budgets", "PUT /api/goals/{id}", a.LedgerWrite(h.updateGoal))
	rt.API("budgets", "DELETE /api/goals/{id}", a.LedgerWrite(h.removeGoal))

	apitoken.BindLedger(rt, d, "GET /api/budgets", h.list, apitoken.PlanningRead, apitoken.TransactionsRead) // used 是支出合計
	apitoken.BindLedger(rt, d, "POST /api/budgets", h.create, apitoken.PlanningWrite)
	apitoken.BindLedger(rt, d, "GET /api/budgets/{id}", h.get, apitoken.PlanningRead)
	apitoken.BindLedger(rt, d, "PUT /api/budgets/{id}", h.update, apitoken.PlanningWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/budgets/{id}", h.remove, apitoken.PlanningWrite)
	apitoken.BindLedger(rt, d, "GET /api/goals", h.listGoals, apitoken.PlanningRead, apitoken.AccountsRead, apitoken.TransactionsRead)
	// 回應裡的已存金額由帳戶餘額或分類支出算出來，和查詢要求相同的讀取權限。
	apitoken.BindLedger(rt, d, "POST /api/goals", h.createGoal, apitoken.PlanningWrite, apitoken.AccountsRead, apitoken.TransactionsRead)
	apitoken.BindLedger(rt, d, "GET /api/goals/{id}", h.getGoal, apitoken.PlanningRead, apitoken.AccountsRead, apitoken.TransactionsRead)
	apitoken.BindLedger(rt, d, "PUT /api/goals/{id}", h.updateGoal, apitoken.PlanningWrite, apitoken.AccountsRead, apitoken.TransactionsRead)
	apitoken.BindLedger(rt, d, "DELETE /api/goals/{id}", h.removeGoal, apitoken.PlanningWrite)
}

type apiError struct {
	Error string `json:"error"`
	Code  string `json:"code"`
	Field string `json:"field,omitzero"`
}

func invalid(field, message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, apiError{message, "ValidationError", field})
}

// clientRef 讀取重送用的識別碼，沒有送時是空字串。
func clientRef(body jsin.Body) (string, error) {
	ref, ok := body.ClientRef()
	if !ok {
		return "", invalid("clientRef", jsin.BadClientRef)
	}
	return ref, nil
}

func missing(message string) error {
	return httpapi.RejectBody(http.StatusNotFound, apiError{Error: message, Code: "NotFound"})
}

const (
	noBudget   = "預算不存在或無權限"
	noCategory = "分類不存在或無權限"
)

func ok() (*httpapi.Response, error) {
	return httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var budgets []Budget
	err := h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) (err error) {
		budgets, err = List(r.Context(), tx, id.OwnerID, r.URL.Query().Get("yearMonth"))
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, budgets)
}

func find(ctx context.Context, q *dbq.Queries, ownerID, id string) (dbq.BudgetsGetRow, error) {
	row, err := q.BudgetsGet(ctx, dbq.BudgetsGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = missing(noBudget)
	}
	return row, err
}

func (h handlers) get(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	row, err := find(r.Context(), dbq.New(h.d.Store.Pool), id.OwnerID, r.PathValue("id"))
	if err != nil {
		return nil, err
	}
	// 和清單不同，沒有 used。
	return httpapi.JSON(http.StatusOK, struct {
		ID         string  `json:"id"`
		CategoryID *string `json:"categoryId"`
		YearMonth  *string `json:"yearMonth"`
		Amount     float64 `json:"amount"`
		CreatedAt  *int64  `json:"createdAt"`
		UpdatedAt  *int64  `json:"updatedAt"`
	}{row.ID, row.CategoryID, row.YearMonth, finite(row.Amount), row.CreatedAt, row.UpdatedAt})
}

// version 是資料列的版本。很舊的資料沒有修改時間，視為 0。
func version(updatedAt *int64) int64 {
	if updatedAt == nil {
		return 0
	}
	return *updatedAt
}

type fields struct {
	categoryID *string // nil 代表全部支出的總預算
	amount     float64
	yearMonth  string
}

var monthPattern = regexp.MustCompile(`^\d{4}-(0[1-9]|1[0-2])$`)

// parse 檢查輸入。month 是修改時才接受的舊欄位名稱。
func parse(body jsin.Body, month any) (fields, error) {
	in := fields{amount: jsin.Number(body["amount"])}
	if !(in.amount >= 1) || math.IsInf(in.amount, 0) || in.amount != math.Trunc(in.amount) {
		return in, invalid("amount", "預算金額必須為正整數")
	}
	if v := body["yearMonth"]; jsin.Truthy(v) {
		month = v
	}
	if jsin.Truthy(month) {
		in.yearMonth = jsin.Text(month)
	}
	if !monthPattern.MatchString(in.yearMonth) {
		return in, invalid("yearMonth", "月份格式無效（需為 YYYY-MM）")
	}
	if v := body["categoryId"]; jsin.Truthy(v) {
		in.categoryID = new(jsin.Text(v))
	}
	return in, nil
}

// check 確認分類存在，而且同月份、同分類還沒有其他預算。資料表沒有唯一索引，要先取得 budgets 鎖。
func (in fields) check(ctx context.Context, q *dbq.Queries, ownerID, selfID string) error {
	if in.categoryID != nil {
		exists, err := q.BudgetsCategoryExists(ctx, dbq.BudgetsCategoryExistsParams{ID: *in.categoryID, UserID: ownerID})
		if err != nil {
			return err
		}
		if !exists {
			return invalid("categoryId", noCategory)
		}
	}
	taken, err := q.BudgetsTaken(ctx, dbq.BudgetsTakenParams{
		UserID: ownerID, YearMonth: in.yearMonth, CategoryID: in.categoryID, ExceptID: selfID,
	})
	if err == nil && taken {
		err = httpapi.RejectBody(http.StatusConflict, apiError{Error: "該月份此分類已存在預算，請改為編輯既有預算", Code: "Conflict"})
	}
	return err
}

// write 取得 domain 的鎖後執行 fn。
//
// 不必鎖帳戶和分類：刪除它們時本來就不處理預算與目標，剛好同時送出的結果和先建立再刪除相同。
func (h handlers) write(ctx context.Context, domain, ownerID string, fn func(pgx.Tx, *dbq.Queries) error) error {
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := store.LockOwner(ctx, tx, domain, ownerID); err != nil {
			return err
		}
		return fn(tx, dbq.New(tx))
	})
}

func (h handlers) create(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	in, err := parse(body, nil)
	if err != nil {
		return nil, err
	}
	ref, err := clientRef(body)
	if err != nil {
		return nil, err
	}
	budgetID, now := ids.New(), h.d.NowMS()
	if ref != "" {
		budgetID = ids.FromRef("budget", id.OwnerID, ref)
	}
	var inserted *bool
	err = h.write(r.Context(), "budgets", id.OwnerID, func(_ pgx.Tx, q *dbq.Queries) error {
		if ref != "" {
			_, err := q.BudgetsGet(r.Context(), dbq.BudgetsGetParams{ID: budgetID, UserID: id.OwnerID})
			missing := errors.Is(err, pgx.ErrNoRows)
			if inserted = new(missing); !missing {
				return err
			}
		}
		if err := in.check(r.Context(), q, id.OwnerID, ""); err != nil {
			return err
		}
		return q.BudgetsInsert(r.Context(), dbq.BudgetsInsertParams{
			ID: budgetID, UserID: id.OwnerID, CategoryID: in.categoryID, Amount: in.amount, YearMonth: in.yearMonth, NowMs: now,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK       bool   `json:"ok"`
		ID       string `json:"id"`
		Inserted *bool  `json:"inserted,omitempty"` // 有送 clientRef 才有，false 代表這是第一次送出時存好的那一筆
	}{true, budgetID, inserted})
}

func (h handlers) update(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body, budgetID, now := jsin.Read(r.Body, maxBody), r.PathValue("id"), int64(0)
	err := h.write(r.Context(), "budgets", id.OwnerID, func(_ pgx.Tx, q *dbq.Queries) error {
		old, err := find(r.Context(), q, id.OwnerID, budgetID)
		if err != nil { // 不存在要比輸入錯誤先回報
			return err
		}
		if err := httpapi.CheckIfSent(version(old.UpdatedAt), body); err != nil {
			return err
		}
		in, err := parse(body, body["month"])
		if err != nil {
			return err
		}
		if err := in.check(r.Context(), q, id.OwnerID, budgetID); err != nil {
			return err
		}
		now = httpapi.NextVersion(h.d.NowMS(), version(old.UpdatedAt))
		return q.BudgetsUpdate(r.Context(), dbq.BudgetsUpdateParams{
			ID: budgetID, UserID: id.OwnerID, CategoryID: in.categoryID, Amount: in.amount, YearMonth: in.yearMonth, NowMs: now,
		})
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK        bool   `json:"ok"`
		ID        string `json:"id"`
		UpdatedAt int64  `json:"updatedAt"`
	}{true, budgetID, now})
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	err := h.write(r.Context(), "budgets", id.OwnerID, func(_ pgx.Tx, q *dbq.Queries) error {
		old, err := find(r.Context(), q, id.OwnerID, r.PathValue("id"))
		if err != nil {
			return err
		}
		if err := httpapi.CheckIfSent(version(old.UpdatedAt), body); err != nil {
			return err
		}
		// 仍然看刪除的筆數，v6 不拿這個鎖。
		n, err := q.BudgetsDelete(r.Context(), dbq.BudgetsDeleteParams{ID: old.ID, UserID: id.OwnerID})
		if err == nil && n == 0 {
			err = missing(noBudget)
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	return ok()
}
