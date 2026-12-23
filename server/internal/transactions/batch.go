package transactions

import (
	"context"
	"errors"
	"fmt"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/usertime"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// RegisterBatch 登記批次刪除、批次修改、批次標籤，以及還原 AI 的新增與備註。
func RegisterBatch(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	const group, base = "transactions", "/api/transactions"
	rt.API(group, "POST "+base+"/batch-delete", d.Access.LedgerWrite(h.batchDelete))
	rt.API(group, "POST "+base+"/batch-update", d.Access.LedgerWrite(h.batchUpdate))
	rt.API(group, "POST "+base+"/batch-tags", d.Access.LedgerWrite(h.batchTags))
	rt.API(group, "POST "+base+"/{txId}/restore-ai-created", d.Access.LedgerWrite(h.restoreCreated))
	rt.API(group, "GET "+base+"/{txId}/restore-ai-note", d.Access.User(h.previewNote))
	rt.API(group, "POST "+base+"/{txId}/restore-ai-note", d.Access.LedgerWrite(h.restoreNote))
}

func checkSize(n int) error {
	switch {
	case n == 0:
		return httpapi.Reject(http.StatusBadRequest, "未選擇任何交易")
	case n > BatchLimit:
		return reject(http.StatusBadRequest, "BatchTooLarge", fmt.Sprintf("單次最多 %d 筆", BatchLimit))
	}
	return nil
}

// selection 是使用者選取的交易。expected 是每一筆看到的版本，沒有列出的不檢查。
type selection struct {
	raw      []any // 回應要原樣送回
	ids      []string
	expected map[string]any
}

func readSelection(body jsin.Body) (selection, error) {
	raw, _ := body["ids"].([]any)
	if err := checkSize(len(raw)); err != nil {
		return selection{}, err
	}
	s := selection{raw: raw, ids: make([]string, len(raw))}
	for i, v := range raw {
		if v != nil {
			s.ids[i] = jsin.Text(v)
		}
	}
	s.expected, _ = body["expected_updated_at"].(map[string]any)
	return s, nil
}

// lock 鎖住選取的交易與連動的那一筆，再依選取的順序檢查是否存在、版本是否相同。
func (s selection) lock(ctx context.Context, tx pgx.Tx, ownerID string) (linked []string, newest int64, err error) {
	rows, err := dbq.New(tx).TransactionsLockMany(ctx, dbq.TransactionsLockManyParams{UserID: ownerID, Ids: s.ids})
	if err != nil {
		return nil, 0, err
	}
	found := make(map[string]dbq.TransactionsLockManyRow, len(rows))
	for _, row := range rows {
		found[row.ID], newest = row, max(newest, row.UpdatedAt)
	}
	for i, id := range s.ids {
		row, ok := found[id]
		if !ok {
			return nil, 0, httpapi.RejectBody(http.StatusNotFound, struct {
				Error     string `json:"error"`
				MissingID any    `json:"missingId"`
			}{"NotFound", s.raw[i]})
		}
		if want := s.expected[id]; want != nil && jsin.Number(want) != float64(row.UpdatedAt) {
			return nil, 0, httpapi.RejectBody(http.StatusConflict, struct {
				Error           string `json:"error"`
				ConflictID      any    `json:"conflictId"`
				ServerUpdatedAt int64  `json:"serverUpdatedAt"`
				Message         string `json:"message"`
			}{"OptimisticLockConflict", s.raw[i], row.UpdatedAt, "此筆已被其他裝置修改，請重新整理後再操作"})
		}
		linked = append(linked, row.LinkedID)
	}
	return linked, newest, nil
}

// inLock 先拿擁有者鎖再執行 work。
func (h handlers) inLock(ctx context.Context, ownerID string, work func(pgx.Tx) error) error {
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		if err := Lock(ctx, tx, ownerID); err != nil {
			return err
		}
		return work(tx)
	})
}

// batchDelete 連同手續費或另一筆轉帳一起刪除。
func (h handlers) batchDelete(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	chosen, err := readSelection(jsin.Read(r.Body, bodyLimit))
	if err != nil {
		return nil, err
	}
	var deleted Deleted
	err = h.inLock(r.Context(), id.OwnerID, func(tx pgx.Tx) error {
		linked, _, err := chosen.lock(r.Context(), tx, id.OwnerID)
		if err != nil {
			return err
		}
		rows, err := eventRows(r.Context(), tx, id.OwnerID, chosen.ids)
		if err != nil {
			return err
		}
		deleted, err = DeleteCascade(r.Context(), tx, h.d, id.OwnerID, append(append([]string{}, chosen.ids...), linked...))
		if err != nil {
			return err
		}
		notify, err := emitAll(r.Context(), tx, h.d, id.OwnerID, webhooks.TransactionDeleted, rows)
		deleted.after = append(deleted.after, notify)
		return err
	})
	if err != nil {
		return nil, err
	}
	deleted.AfterCommit()
	return httpapi.JSON(http.StatusOK, struct {
		AffectedIDs   []string `json:"affectedIds"`
		AffectedCount int      `json:"affectedCount"`
		Deleted       int      `json:"deleted"`
	}{deleted.IDs, len(deleted.IDs), len(deleted.IDs)})
}

// batchUpdate 只改分類、帳戶和日期，連同各自的手續費。和 Node 一樣可以指定父分類。
// Node 不會改手續費那一筆，換帳戶之後手續費還留在原本的帳戶。
func (h handlers) batchUpdate(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, body := r.Context(), jsin.Read(r.Body, bodyLimit)
	chosen, err := readSelection(body)
	if err != nil {
		return nil, err
	}
	source := body["patch"]
	if !jsin.Truthy(source) {
		source = body["fields"]
	}
	fields, _ := source.(map[string]any)
	sent := len(fields)
	switch v := source.(type) { // 展開文字或陣列也會得到欄位，只是沒有一個有效
	case string:
		sent = len(v)
	case []any:
		sent = len(v)
	}
	if sent == 0 {
		return nil, httpapi.Reject(http.StatusBadRequest, "未指定更新欄位")
	}
	change := dbq.TransactionsBatchUpdateParams{UserID: id.OwnerID, Ids: chosen.ids}
	change.CategoryID, change.SetCategory = column(fields, "categoryId")
	change.AccountID, change.SetAccount = column(fields, "accountId")
	date, setDate := column(fields, "date")
	change.SetDate = setDate

	var notify func()
	err = h.inLock(ctx, id.OwnerID, func(tx pgx.Tx) error {
		if err := checkOwned(ctx, tx, id.OwnerID, truthy(fields["categoryId"]), truthy(fields["accountId"])); err != nil {
			return err
		}
		if setDate {
			if date != nil {
				change.Date = usertime.NormalizeDate(*date)
			}
			if change.Date == "" {
				return httpapi.Reject(http.StatusBadRequest, "日期格式無效")
			}
		}
		linked, newest, err := chosen.lock(ctx, tx, id.OwnerID)
		if err != nil {
			return err
		}
		change.LinkedIds = linked
		if !change.SetCategory && !change.SetAccount && !change.SetDate {
			return httpapi.Reject(http.StatusBadRequest, "無有效更新欄位")
		}
		change.NowMs = httpapi.NextVersion(h.d.NowMS(), newest)
		if err := dbq.New(tx).TransactionsBatchUpdate(ctx, change); err != nil {
			return err
		}
		rows, err := eventRows(ctx, tx, id.OwnerID, chosen.ids)
		if err != nil {
			return err
		}
		notify, err = emitAll(ctx, tx, h.d, id.OwnerID, webhooks.TransactionUpdated, rows)
		return err
	})
	if err != nil {
		return nil, err
	}
	notify()
	return httpapi.JSON(http.StatusOK, struct {
		AffectedIDs   []any `json:"affectedIds"`
		AffectedCount int   `json:"affectedCount"`
		Updated       int   `json:"updated"`
		UpdatedAt     int64 `json:"updatedAt"`
	}{chosen.raw, len(chosen.raw), len(chosen.raw), change.NowMs})
}

// column 讀取要寫入的欄位。沒有送和送 null 不同，null 會清掉原本的值。
func column(fields map[string]any, key string) (value *string, sent bool) {
	v, sent := fields[key]
	if v == nil {
		return nil, sent
	}
	text := jsin.Text(v)
	return &text, true
}

func checkOwned(ctx context.Context, tx pgx.Tx, ownerID, categoryID, accountID string) error {
	foreign := func(code, message string) error {
		return httpapi.RejectBody(http.StatusUnprocessableEntity, struct {
			Error   string `json:"error"`
			Message string `json:"message"`
		}{code, message})
	}
	q := dbq.New(tx)
	if categoryID != "" {
		_, err := q.TransactionsCategory(ctx, dbq.TransactionsCategoryParams{ID: categoryID, UserID: ownerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return foreign("CategoryForeign", "分類不存在或無權限")
		}
		if err != nil {
			return err
		}
	}
	if accountID != "" {
		_, err := q.TransactionsAccount(ctx, dbq.TransactionsAccountParams{ID: accountID, UserID: ownerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return foreign("AccountForeign", "帳戶不存在或無權限")
		}
		return err
	}
	return nil
}

func (h handlers) batchTags(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, bodyLimit)
	ids := tags.DedupeIDs(body["ids"])
	if err := checkSize(len(ids)); err != nil {
		return nil, err
	}
	action, _ := body["action"].(string)
	if action != "add" && action != "remove" {
		return nil, invalid("action", "action 須為 add 或 remove")
	}
	var out tags.BatchResult
	err := h.inLock(r.Context(), id.OwnerID, func(tx pgx.Tx) (err error) {
		out, err = tags.BatchChange(r.Context(), tx, id.OwnerID, ids, tags.DedupeIDs(body["tagIds"]), action == "add", h.d.NowMS())
		return err
	})
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK         bool     `json:"ok"`
		Changed    int      `json:"changed"`
		SkippedIDs []string `json:"skippedIds"`
	}{true, out.Changed, out.Skipped})
}
