package transactions

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/tags"
)

type detail struct {
	ID                  string             `json:"id"`
	AccountID           *string            `json:"accountId"`
	ToAccountID         *string            `json:"toAccountId"`
	Type                string             `json:"type"`
	Amount              float64            `json:"amount"`
	Currency            string             `json:"currency"`
	OriginalAmount      *float64           `json:"originalAmount"`
	FXRate              *string            `json:"fxRate"`
	FXFee               *float64           `json:"fxFee"`
	TWDAmount           *float64           `json:"twdAmount"`
	Date                string             `json:"date"`
	CategoryID          *string            `json:"categoryId"`
	Note                string             `json:"note"`
	ExcludeFromStats    bool               `json:"excludeFromStats"`
	IsFXFee             bool               `json:"isFxFee"`
	LinkedID            string             `json:"linkedId"`
	SourceRecurringID   *string            `json:"sourceRecurringId"`
	SourceRecurringName *string            `json:"sourceRecurringName"`
	ScheduledDate       *string            `json:"scheduledDate"`
	CreatedAt           *int64             `json:"createdAt"`
	UpdatedAt           int64              `json:"updatedAt"`
	Tags                []tags.Tag         `json:"tags"`
	Attachments         []attachments.Item `json:"attachments"`
}

func (h handlers) get(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, txID := r.Context(), r.PathValue("txId")
	var out detail
	err := h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		t, err := q.TransactionsGet(ctx, dbq.TransactionsGetParams{ID: txID, UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return httpapi.Reject(http.StatusNotFound, "NotFound")
		}
		if err != nil {
			return err
		}
		out = detail{
			ID: t.ID, AccountID: t.AccountID, ToAccountID: optional(deText(t.TransferToAccountID)), Type: t.Type,
			Amount: t.Amount, Currency: money.NormalizeCurrency(deText(t.Currency)), OriginalAmount: t.OriginalAmount,
			FXRate: t.FxRate, FXFee: t.FxFee, TWDAmount: t.TwdAmount, Date: t.Date, CategoryID: t.CategoryID,
			Note: deText(t.Note), ExcludeFromStats: deInt(t.ExcludeFromStats) == 1, IsFXFee: deInt(t.IsFxFee) == 1,
			LinkedID: deText(t.LinkedID), SourceRecurringID: optional(deText(t.SourceRecurringID)),
			ScheduledDate: optional(deText(t.ScheduledDate)), CreatedAt: t.CreatedAt, UpdatedAt: deInt(t.UpdatedAt),
		}
		if t.TwdAmount == nil || *t.TwdAmount == 0 {
			out.TWDAmount = &t.Amount // 舊版匯入的 twd_amount 可能是 0
		}
		if out.SourceRecurringID != nil {
			name, err := q.TransactionsRecurringName(ctx, dbq.TransactionsRecurringNameParams{ID: *out.SourceRecurringID, UserID: id.OwnerID})
			if err == nil {
				out.SourceRecurringName = &name
			} else if !errors.Is(err, pgx.ErrNoRows) {
				return err
			}
		}
		tagged, err := tags.ForTransactions(ctx, tx, id.OwnerID, []string{txID})
		if err != nil {
			return err
		}
		out.Tags = tagged[txID]
		files, err := attachments.List(ctx, tx, id.OwnerID, txID)
		if err != nil {
			return err
		}
		ledgerID := ""
		if id.Ledger != nil {
			ledgerID = id.Ledger.ID
		}
		out.Attachments = attachments.RequestItems(files, ledgerID, r.URL.Path)
		return nil
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, out)
}
