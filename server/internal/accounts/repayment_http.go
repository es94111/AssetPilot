package accounts

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// owned 找出屬於 ownerID 的帳戶，找不到時回傳 none 的結果。
func owned(ctx context.Context, q *dbq.Queries, ownerID, id string, none func() error) (dbq.Account, error) {
	a, err := q.AccountsGet(ctx, dbq.AccountsGetParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		err = none()
	}
	return a, err
}

func (h handlers) repaymentCards(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := r.Context()
	var from dbq.Account
	var cards []PayableCard
	err := h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		var err error
		from, err = owned(ctx, dbq.New(tx), id.OwnerID, r.PathValue("id"), func() error { return missing("NotFound") })
		if err != nil {
			return err
		}
		if deref(from.AccountType) == creditCardType {
			return httpapi.RejectBody(http.StatusBadRequest, apiError{Error: "付款帳戶不可為信用卡", Code: "NotCreditCardPayer"})
		}
		cards, err = CollectPayableCards(ctx, tx, id.OwnerID, from.ID, deref(from.Currency))
		return err
	})
	if err != nil {
		return nil, err
	}
	var debt float64
	for _, c := range cards {
		debt += c.Debt
	}
	return httpapi.JSON(http.StatusOK, struct {
		FromAccount    payer         `json:"fromAccount"`
		Cards          []PayableCard `json:"cards"`
		TotalDebt      float64       `json:"totalDebt"`
		MinTotalAmount int           `json:"minTotalAmount"`
		SnapshotAt     string        `json:"snapshotAt"`
	}{payer{from.ID, from.Name, money.NormalizeCurrency(deref(from.Currency))}, cards, debt, len(cards), usertime.ISO(h.d.Now())})
}

type payer struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Currency string `json:"currency"`
}

func invalidTotal() error {
	return httpapi.RejectBody(http.StatusBadRequest, apiError{Error: "還款總金額須為大於 0 的整數", Code: "InvalidTotalAmount"})
}

const noParameters = "缺少必要參數"

// repaymentTotal 決定還款總金額。有 totalAmount 時忽略舊格式的 repayments。
func repaymentTotal(body jsin.Body) (total float64, mode string, err error) {
	if v := body["totalAmount"]; v != nil && jsin.Trim(text(v)) != "" {
		total, mode = jsin.Number(v), InputTotal
	} else {
		items, _ := body["repayments"].([]any)
		if len(items) == 0 {
			return 0, "", httpapi.Reject(http.StatusBadRequest, noParameters)
		}
		if total, err = sumItems(items); err != nil {
			return 0, "", err
		}
		mode = InputLegacyItems
	}
	// 分配用 64 位元整數計算，超過範圍的金額也當成無效。NaN 會落在第一個條件。
	if !(total > 0 && total < math.MaxInt64) || total != math.Trunc(total) {
		return 0, "", invalidTotal()
	}
	return total, mode, nil
}

// sumItems 用十進位加總，0.1 + 0.2 這類金額才能正確判斷是不是整數。
func sumItems(items []any) (float64, error) {
	var sum, amount apd.Decimal
	for _, item := range items {
		fields, _ := item.(map[string]any)
		n := jsin.Number(fields["amount"])
		if math.IsInf(n, 0) {
			return 0, invalidTotal()
		}
		if math.IsNaN(n) {
			continue
		}
		if _, err := amount.SetFloat64(n); err != nil {
			return 0, err
		}
		if _, err := money.Default.Add(&sum, &sum, &amount); err != nil {
			return 0, err
		}
	}
	var whole apd.Decimal
	if _, _ = whole.Reduce(&sum); whole.Exponent < 0 {
		return 0, invalidTotal()
	}
	return sum.Float64()
}

func (h handlers) repay(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body, now := r.Context(), jsin.Read(r.Body, maxBody), h.d.NowMS()
	if !jsin.Truthy(body["fromAccountId"]) {
		return nil, httpapi.Reject(http.StatusBadRequest, noParameters)
	}
	date := usertime.NormalizeDate(truthyText(body["date"]))
	if date == "" {
		var err error
		if date, err = usertime.Today(h.d.Now(), id.Timezone); err != nil {
			return nil, err
		}
	}
	order := RepaymentOrder{OwnerID: id.OwnerID, FromAccountID: text(body["fromAccountId"]), Date: date}
	if ref, ok := body.ClientRef(); !ok {
		return nil, invalid("clientRef", jsin.BadClientRef)
	} else if ref != "" {
		order.SummaryID = RepaymentID(id.OwnerID, ref)
	}
	var result RepaymentResult
	var booked *BookedRepayment
	writing := false
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		writing = false // InTx 可能重跑，第二次被拒絕時不能當成寫入失敗
		// 欠款要在上鎖後才算，同時送出兩次全額還款時，第二次才會看到已經還清。
		if err := LockRepayment(ctx, tx, id.OwnerID); err != nil {
			return err
		}
		// 重送要先找第一次的結果。第一次可能已經還清，照平常檢查會說沒有可還款的信用卡。
		var err error
		if order.SummaryID != "" {
			if booked, err = FindRepayment(ctx, tx, id.OwnerID, order.SummaryID); err != nil || booked != nil {
				return err
			}
		}
		if err := prepare(ctx, tx, &order, body); err != nil {
			return err
		}
		writing = true
		result, err = ExecuteRepayment(ctx, tx, order, now)
		return err
	})
	if err != nil && writing && ctx.Err() == nil && !store.IsUnavailable(err) {
		h.d.Log.Error("還款寫入失敗", "err", err)
		obs.Capture(r, err)
		return nil, httpapi.Reject(http.StatusInternalServerError, "還款寫入失敗，本次全部未寫入")
	}
	if err != nil {
		return nil, err
	}
	out := repaymentReply{true, result.SummaryID, date, body["fromAccountId"], order.FromCurrency, order.Total, result.Allocations, nil}
	if booked != nil {
		out = repaymentReply{true, booked.SummaryID, booked.Date, booked.FromAccountID, booked.Currency, booked.Total, booked.Allocations, nil}
	}
	if order.SummaryID != "" {
		out.Inserted = new(booked == nil)
	}
	return httpapi.JSON(http.StatusOK, out)
}

type repaymentReply struct {
	OK            bool               `json:"ok"`
	SummaryID     string             `json:"summaryId"`
	Date          string             `json:"date"`
	FromAccountID any                `json:"fromAccountId"`
	Currency      string             `json:"currency"`
	TotalAmount   float64            `json:"totalAmount"`
	Allocations   []PublicAllocation `json:"allocations"`
	Inserted      *bool              `json:"inserted,omitempty"` // 有送 clientRef 才有，false 代表這是第一次的結果
}

// prepare 依 Node 的順序檢查還款請求，並算出分配結果。
func prepare(ctx context.Context, tx pgx.Tx, order *RepaymentOrder, body jsin.Body) error {
	from, err := owned(ctx, dbq.New(tx), order.OwnerID, order.FromAccountID, func() error {
		return httpapi.Reject(http.StatusBadRequest, "付款帳戶不存在")
	})
	if err != nil {
		return err
	}
	if deref(from.AccountType) == creditCardType {
		return httpapi.Reject(http.StatusBadRequest, "付款帳戶不可為信用卡")
	}
	if order.Total, order.InputMode, err = repaymentTotal(body); err != nil {
		return err
	}
	order.FromAccountName, order.FromCurrency = from.Name, money.NormalizeCurrency(deref(from.Currency))
	cards, err := CollectPayableCards(ctx, tx, order.OwnerID, order.FromAccountID, order.FromCurrency)
	if err != nil {
		return err
	}
	if len(cards) == 0 {
		return httpapi.RejectBody(http.StatusBadRequest, apiError{Error: "此付款帳戶目前沒有可還款的信用卡", Code: "NoPayableCards"})
	}
	if order.Total < float64(len(cards)) {
		return httpapi.RejectBody(http.StatusBadRequest, apiError{
			Error: fmt.Sprintf("金額過小，至少需 %d 才能讓每張卡都分配到", len(cards)), Code: "TotalAmountTooSmall",
		})
	}
	order.Details, err = ComputeRepayment(ctx, tx, order.OwnerID, order.FromCurrency, order.Total, cards)
	var input rates.InputError
	if errors.As(err, &input) { // 例如分配到的金額換成卡片幣別後不到 0.01
		return httpapi.Reject(http.StatusInternalServerError, input.Error())
	}
	return err
}

func (h handlers) repaymentSummary(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx := r.Context()
	var s dbq.CreditCardRepaymentSummary
	var cards []AllocationStatus
	var stale bool
	err := h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		var err error
		s, err = dbq.New(tx).AccountsRepaymentSummary(ctx, dbq.AccountsRepaymentSummaryParams{ID: r.PathValue("id"), UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return missing("NotFound")
		}
		if err != nil {
			return err
		}
		cards, stale, err = EvaluateRepayment(ctx, tx, id.OwnerID, s.Date, s.FromAccountID, s.Allocations)
		return err
	})
	if err != nil {
		return nil, err
	}
	// 付款帳戶的名稱和幣別用當時保存的，帳戶改名後不跟著變。
	return httpapi.JSON(http.StatusOK, struct {
		ID          string             `json:"id"`
		Date        string             `json:"date"`
		FromAccount payer              `json:"fromAccount"`
		TotalAmount float64            `json:"totalAmount"`
		InputMode   string             `json:"inputMode"`
		CreatedAt   string             `json:"createdAt"`
		Stale       bool               `json:"stale"`
		Allocations []AllocationStatus `json:"allocations"`
	}{s.ID, s.Date, payer{s.FromAccountID, s.FromAccountName, s.FromCurrency}, s.TotalAmount, s.InputMode,
		usertime.ISOMillis(s.CreatedAt), stale, cards})
}
