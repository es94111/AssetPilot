package invoices

import (
	"context"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const (
	proportional = "proportional"
	manual       = "manual"
	// maxSafe 是 Number.MAX_SAFE_INTEGER。
	maxSafe = 1<<53 - 1
)

type row = dbq.InvoicesOneRow

// invoice 對應 serializeInvoice。
type invoice struct {
	ID                  string   `json:"id"`
	InvoiceNumber       string   `json:"invoiceNumber"`
	IssueDate           string   `json:"issueDate"`
	IssuedAt            string   `json:"issuedAt"`
	Period              string   `json:"period"`
	SellerName          string   `json:"sellerName"`
	SellerID            string   `json:"sellerId"`
	Currency            string   `json:"currency"`
	InvoiceTotal        int64    `json:"invoiceTotal"`
	TransactionID       *string  `json:"transactionId"`
	PaidAmount          *float64 `json:"paidAmount"`
	VoucherAmount       *int64   `json:"voucherAmount"`
	FullyVoucherCovered bool     `json:"fullyVoucherCovered"`
	BindingStatus       string   `json:"bindingStatus"`
	MatchReason         *string  `json:"matchReason"`
	AllocationMethod    string   `json:"allocationMethod"`
	Ignored             bool     `json:"ignored"`
}

type detailItem struct {
	ID               string  `json:"id"`
	Name             string  `json:"name"`
	Quantity         *string `json:"quantity"`
	UnitPrice        *string `json:"unitPrice"`
	Subtotal         *string `json:"subtotal"`
	AdjustedSubtotal *string `json:"adjustedSubtotal"`
	CategoryID       *string `json:"categoryId"`
	ManualAmount     *int64  `json:"manualAmount"`
	NetAmount        *int64  `json:"netAmount"`
}

type detail struct {
	invoice
	AllocationStatus  string       `json:"allocationStatus"`
	UnallocatedAmount int64        `json:"unallocatedAmount"`
	Items             []detailItem `json:"items"`
}

func matchReason(r row) *string {
	reason := "pending"
	switch {
	case r.TransactionID != nil:
		return nil
	case r.FullyVoucherCovered:
		reason = "fully_covered"
	case r.AutoMatchBlocked:
		reason = "released"
	case r.ExpenseCount == 0:
		reason = "no_match"
	case r.ExpenseCount > 1 || r.InvoiceCount > 1:
		reason = "multiple_matches"
	}
	return &reason
}

// ignored 是使用者選了「不處理」。資料表沒有這個欄位，記成沒有綁定、不再自動配對、綁定金額是 0。
//
// 綁定時一定大於 0，刪除交易後留下的也是當時的金額，所以 0 只會是這裡寫的。綁定、解除綁定會改掉它，
// 其他流程不會。不能記在 retry_match_at：match_expense_invoices 遇到有值的發票會清成 NULL，
// 而且每 10 秒的 RetryMatches 就是用它找要補做的帳本。v6 看到的是解除過綁定的發票。
func ignored(r row) bool {
	return r.TransactionID == nil && r.AutoMatchBlocked && r.BoundAmount != nil && *r.BoundAmount == 0
}

func serialize(r row) invoice {
	out := invoice{
		ID: r.ID, InvoiceNumber: r.InvoiceNumber, IssueDate: r.IssueDate, IssuedAt: r.IssuedAt, Period: r.Period,
		SellerName: r.SellerName, SellerID: r.SellerID, Currency: "TWD", InvoiceTotal: r.InvoiceTotal,
		TransactionID: r.TransactionID, PaidAmount: r.PaidAmount, VoucherAmount: r.VoucherAmount,
		FullyVoucherCovered: r.FullyVoucherCovered, BindingStatus: "unlinked", MatchReason: matchReason(r),
		AllocationMethod: r.AllocationMethod, Ignored: ignored(r),
	}
	if r.TransactionID != nil {
		out.BindingStatus = "linked"
	} else if r.FullyVoucherCovered || r.InvoiceTotal == 0 {
		out.PaidAmount = new(float64)
	}
	return out
}

// payment 是判斷分攤狀態所需的發票欄位，對應 AllocationInput。
type payment struct {
	linked   bool
	paid     *float64
	bound    *int64
	method   string
	total    int64
	discount string
}

func (r payment) status(items []dbq.ExpenseInvoiceItem) (string, Allocation, error) {
	switch {
	case !r.linked:
		return "unlinked", Allocation{}, nil
	case len(items) == 0:
		return "no_items", Allocation{}, nil
	case r.paid == nil || !twdAmount(*r.paid) || r.bound == nil || *r.bound != int64(*r.paid):
		return "pending", Allocation{}, nil
	}
	paid := int64(*r.paid)
	lines := make([]Item, len(items))
	complete, adjusted := true, true
	for i, item := range items {
		lines[i] = Item{item.Subtotal, item.AdjustedSubtotal}
		complete = complete && item.Subtotal != ""
		adjusted = adjusted && item.AdjustedSubtotal != ""
	}
	if r.method == proportional {
		if !adjusted {
			return "pending", Allocation{}, nil
		}
		out, err := AllocateInvoiceAmounts(lines, paid, r.total, r.discount)
		if err != nil || out.UnallocatedAmount > 0 {
			return "pending", Allocation{UnallocatedAmount: out.UnallocatedAmount}, err
		}
		return "ready", out, nil
	}
	amounts := make([]int64, len(items))
	var sum int64
	for i, item := range items {
		// 每加一項就檢查，合計不會超出 int64。
		if item.ManualAmount == nil || *item.ManualAmount > maxSafe || sum > paid {
			return "pending", Allocation{}, nil
		}
		amounts[i] = *item.ManualAmount
		sum += amounts[i]
	}
	if sum != paid {
		return "pending", Allocation{}, nil
	}
	if complete {
		covered, err := ItemsCoverTotal(lines, r.total, r.discount)
		if err != nil || !covered {
			return "pending", Allocation{UnallocatedAmount: paid}, err
		}
	}
	return "ready", Allocation{ItemAmounts: amounts}, nil
}

// getRow 對應 getInvoiceRow。
func getRow(ctx context.Context, q *dbq.Queries, ownerID, invoiceID string) (row, error) {
	r, err := q.InvoicesOne(ctx, dbq.InvoicesOneParams{UserID: ownerID, InvoiceID: invoiceID})
	if errors.Is(err, pgx.ErrNoRows) {
		return r, Error(http.StatusNotFound, "NotFound", "找不到這張發票")
	}
	return r, err
}

func getItems(ctx context.Context, q *dbq.Queries, ownerID, invoiceID string) ([]dbq.ExpenseInvoiceItem, error) {
	return q.InvoicesItems(ctx, dbq.InvoicesItemsParams{UserID: ownerID, InvoiceID: invoiceID})
}

// detail 對應 getInvoiceDetail。
func (s *Service) detail(ctx context.Context, ownerID, invoiceID string) (detail, error) {
	var out detail
	err := s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		r, err := getRow(ctx, q, ownerID, invoiceID)
		if err != nil {
			return err
		}
		items, err := getItems(ctx, q, ownerID, invoiceID)
		if err != nil {
			return err
		}
		out = detail{invoice: serialize(r), Items: make([]detailItem, len(items))}
		var split Allocation
		if r.TransactionID == nil && out.PaidAmount != nil && len(items) > 0 {
			out.AllocationStatus, split.ItemAmounts = "ready", make([]int64, len(items)) // 全額折抵或零元發票
		} else {
			p := payment{r.TransactionID != nil, r.PaidAmount, r.BoundAmount, r.AllocationMethod, r.InvoiceTotal, r.DetailsDiscountTotal}
			if out.AllocationStatus, split, err = p.status(items); err != nil {
				return err
			}
		}
		out.UnallocatedAmount = split.UnallocatedAmount
		for i, item := range items {
			out.Items[i] = detailItem{
				ID: item.ID, Name: item.Name, Quantity: item.Quantity, UnitPrice: item.UnitPrice,
				Subtotal: optional(item.Subtotal), AdjustedSubtotal: optional(item.AdjustedSubtotal),
				CategoryID: item.CategoryID, ManualAmount: item.ManualAmount,
			}
			if split.ItemAmounts != nil {
				out.Items[i].NetAmount = &split.ItemAmounts[i]
			}
		}
		return nil
	})
	return out, err
}

func (s *Service) respondDetail(ctx context.Context, ownerID, invoiceID string) (*httpapi.Response, error) {
	out, err := s.detail(ctx, ownerID, invoiceID)
	if err != nil {
		return nil, err
	}
	return apitoken.JSON(http.StatusOK, out)
}

func optional(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

type counts struct {
	Total    int64 `json:"total"`
	Linked   int64 `json:"linked"`
	Unlinked int64 `json:"unlinked"`
	Pending  int64 `json:"pending"` // 還要使用者決定的，不含不處理與全額折抵
}

type list struct {
	Invoices []invoice `json:"invoices"`
	Counts   counts    `json:"counts"`
	Page     int       `json:"page"`
	Limit    int       `json:"limit"`
}

// list 對應 listInvoices。status 是空字串、linked 或 unlinked。
func (s *Service) list(ctx context.Context, ownerID, status string, page, limit int) (list, error) {
	out := list{Page: page, Limit: limit}
	err := s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		n, err := q.InvoicesCounts(ctx, ownerID)
		if err != nil {
			return err
		}
		out.Counts = counts{n.Total, n.Total - n.Unlinked, n.Unlinked, n.Pending}
		rows, err := q.InvoicesPage(ctx, dbq.InvoicesPageParams{
			UserID: ownerID, Status: status, PageLimit: int32(limit), PageOffset: int32((page - 1) * limit),
		})
		out.Invoices = make([]invoice, len(rows))
		for i, r := range rows {
			out.Invoices[i] = serialize(row(r))
		}
		return err
	})
	return out, err
}

// candidates 對應 getInvoiceCandidates。date 是空字串時用發票的日期。
func (s *Service) candidates(ctx context.Context, ownerID, invoiceID, date string) ([]Candidate, error) {
	out := []Candidate{}
	err := s.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		r, err := getRow(ctx, q, ownerID, invoiceID)
		if err != nil || r.FullyVoucherCovered {
			return err
		}
		if date == "" {
			date = r.IssueDate
		}
		rows, err := q.InvoicesCandidates(ctx, dbq.InvoicesCandidatesParams{
			UserID: ownerID, Date: date, InvoiceID: invoiceID, InvoiceTotal: r.InvoiceTotal,
		})
		for _, c := range rows {
			out = append(out, Candidate{c.ID, c.Date, c.Amount, deref(c.Note), deref(c.AccountName)})
		}
		return err
	})
	return out, err
}
