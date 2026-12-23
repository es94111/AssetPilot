package reconciliation

import (
	"encoding/json/jsontext"
	"errors"
	"fmt"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

type sessionView struct {
	ID             string `json:"id"`
	SourceKind     string `json:"sourceKind"`
	SourceFormat   string `json:"sourceFormat"`
	Filename       string `json:"filename"`
	Currency       string `json:"currency"`
	PeriodStart    string `json:"periodStart"`
	PeriodEnd      string `json:"periodEnd"`
	StatementTotal int64  `json:"statementTotal"`
	LedgerTotal    int64  `json:"ledgerTotal"`
	MatchedCount   int64  `json:"matchedCount"`
	Counts         Counts `json:"counts"`
	CreatedAt      int64  `json:"createdAt"`
}

func viewSession(s dbq.ReconciliationSession) sessionView {
	return sessionView{
		ID: s.ID, SourceKind: s.SourceKind, SourceFormat: s.SourceFormat, Filename: s.Filename, Currency: s.Currency,
		PeriodStart: s.PeriodStart, PeriodEnd: s.PeriodEnd, StatementTotal: s.StatementTotal, LedgerTotal: s.LedgerTotal,
		MatchedCount: s.MatchedCount, Counts: Counts{s.LedgerOnlyCount, s.StatementOnlyCount, s.AmountMismatchCount}, CreatedAt: s.CreatedAt,
	}
}

type itemView struct {
	ID string `json:"id"`
	Diff
}

func ledgerID(id auth.Identity) string {
	if id.Ledger == nil {
		return ""
	}
	return id.Ledger.ID
}

// sessionLimit 對應 limit 參數：最少 1、最多 100，沒有填寫是 20。
// 看不懂的文字和小數在 Node 會被 PostgreSQL 拒絕而回 500，這裡相同。
func sessionLimit(raw string) (int32, error) {
	limit := 20.0
	if raw != "" {
		limit = jsin.Number(raw)
	}
	limit = max(1, min(100, limit)) // NaN 會保留
	if limit != math.Trunc(limit) || math.IsNaN(limit) {
		return 0, fmt.Errorf("limit 不是整數：%q", raw)
	}
	return int32(limit), nil
}

func (h handlers) listSessions(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	limit, err := sessionLimit(r.URL.Query().Get("limit"))
	if err != nil {
		return nil, err
	}
	rows, err := dbq.New(h.d.Store.Pool).ReconciliationSessions(r.Context(), dbq.ReconciliationSessionsParams{
		UserID: id.OwnerID, LedgerID: ledgerID(id), MaxRows: limit,
	})
	if err != nil {
		return nil, err
	}
	out := make([]sessionView, len(rows))
	for i, row := range rows {
		out[i] = viewSession(row)
	}
	return httpapi.JSON(http.StatusOK, map[string]any{"sessions": out})
}

// session 回傳單次對帳結果。別的帳本或別人的紀錄一律 404，不透露是否存在。
func (h handlers) session(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q := dbq.New(h.d.Store.Pool)
	s, err := q.ReconciliationSession(r.Context(), dbq.ReconciliationSessionParams{
		ID: r.PathValue("sessionId"), UserID: id.OwnerID, LedgerID: ledgerID(id),
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, httpapi.Reject(http.StatusNotFound, "找不到對帳結果")
	}
	if err != nil {
		return nil, err
	}
	rows, err := q.ReconciliationItems(r.Context(), dbq.ReconciliationItemsParams{SessionID: s.ID, UserID: id.OwnerID})
	if err != nil {
		return nil, err
	}
	items := make([]itemView, len(rows))
	for i, row := range rows {
		items[i] = itemView{row.ID, Diff{
			Kind: row.Kind, Confidence: row.Confidence, LedgerID: row.LedgerID, StatementLine: int(row.StatementLine),
			Date: row.Date, Direction: row.Direction,
			LedgerAmount: row.LedgerAmount, StatementAmount: row.StatementAmount, Difference: row.Difference,
			LedgerDescription: row.LedgerDescription, StatementDescription: row.StatementDescription,
		}}
	}
	skipped := jsontext.Value("{}")
	if v, err := parseJSON([]byte(s.SkippedTypes)); err == nil {
		skipped = appendJSON(nil, v)
	}
	return httpapi.JSON(http.StatusOK, map[string]any{
		"session": struct {
			sessionView
			AccountID    string         `json:"accountId"`
			SkippedTypes jsontext.Value `json:"skippedTypes"`
		}{viewSession(s), s.AccountID, skipped},
		"items": items,
	})
}
