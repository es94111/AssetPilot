package transactions

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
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

	apitoken.BindLedger(rt, d, "POST /api/transactions/{txId}/restore-ai-note", h.restoreNote, apitoken.ActivityWrite, apitoken.TransactionsWrite, apitoken.TransactionsRead)
	apitoken.BindLedger(rt, d, "GET /api/transactions/{txId}/restore-ai-note", h.previewNote, apitoken.ActivityRead, apitoken.TransactionsRead)
	apitoken.BindLedger(rt, d, "POST /api/transactions/{txId}/restore-ai-created", h.restoreCreated, apitoken.ActivityWrite, apitoken.TransactionsWrite)
	apitoken.BindLedger(rt, d, "POST /api/transactions/batch-delete", h.batchDelete, apitoken.BatchWrite, apitoken.TransactionsWrite, apitoken.ActivityWrite)
	apitoken.BindLedger(rt, d, "POST /api/transactions/batch-update", h.batchUpdate, apitoken.BatchWrite, apitoken.TransactionsWrite, apitoken.ActivityWrite)
	apitoken.BindLedger(rt, d, "POST /api/transactions/batch-tags", h.batchTags, apitoken.BatchWrite, apitoken.TransactionsWrite)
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

// locked 是鎖住的交易：選取的，以及各自連動的那一筆（手續費、原交易，或另一筆轉帳）。
type locked map[string]dbq.TransactionsLockManyRow

func (l locked) newest() (at int64) {
	for _, t := range l {
		at = max(at, t.UpdatedAt)
	}
	return at
}

func (l locked) linked(ids []string) []string {
	out := make([]string, len(ids))
	for i, id := range ids {
		out[i] = l[id].LinkedID
	}
	return out
}

// mains 是只選了手續費時，沒有一起選取的原交易。
func (l locked) mains(ids []string) (out []string) {
	chosen := make(map[string]bool, len(ids))
	for _, id := range ids {
		chosen[id] = true
	}
	for _, id := range ids {
		if main, ok := l[l[id].LinkedID]; ok && l[id].IsFee && !chosen[main.ID] {
			out = append(out, main.ID)
		}
	}
	return out
}

// withoutTransfers 把選取的交易分成一般收支與轉帳。
func (l locked) withoutTransfers(ids []string) (rest, transfers []string) {
	for _, id := range ids {
		if isTransfer(l[id].Type) {
			transfers = append(transfers, id)
		} else {
			rest = append(rest, id)
		}
	}
	return rest, transfers
}

// peers 是轉帳的另一筆。舊版曾經清掉連結，找不到時略過。
func (l locked) peers(ids []string) (out []string) {
	for _, id := range ids {
		if peer, ok := l[l[id].LinkedID]; ok && isTransfer(l[id].Type) && isTransfer(peer.Type) && peer.LinkedID == id {
			out = append(out, peer.ID)
		}
	}
	return out
}

// lock 鎖住選取的交易與連動的那一筆，再依選取的順序檢查是否存在、版本是否相同。
func (s selection) lock(ctx context.Context, tx pgx.Tx, ownerID string) (locked, error) {
	rows, err := dbq.New(tx).TransactionsLockMany(ctx, dbq.TransactionsLockManyParams{UserID: ownerID, Ids: s.ids})
	if err != nil {
		return nil, err
	}
	found := make(locked, len(rows))
	for _, row := range rows {
		found[row.ID] = row
	}
	for i, id := range s.ids {
		row, ok := found[id]
		if !ok {
			return nil, httpapi.RejectBody(http.StatusNotFound, struct {
				Error     string `json:"error"`
				MissingID any    `json:"missingId"`
			}{"NotFound", s.raw[i]})
		}
		if want := s.expected[id]; want != nil && jsin.Number(want) != float64(row.UpdatedAt) {
			return nil, httpapi.RejectBody(http.StatusConflict, struct {
				Error           string `json:"error"`
				ConflictID      any    `json:"conflictId"`
				ServerUpdatedAt int64  `json:"serverUpdatedAt"`
				Message         string `json:"message"`
			}{"OptimisticLockConflict", s.raw[i], row.UpdatedAt, "此筆已被其他裝置修改，請重新整理後再操作"})
		}
	}
	return found, nil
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
		found, err := chosen.lock(r.Context(), tx, id.OwnerID)
		if err != nil {
			return err
		}
		// 只選手續費時原交易也會一起刪除，要另外通知。
		rows, err := eventRows(r.Context(), tx, id.OwnerID, slices.Concat(chosen.ids, found.mains(chosen.ids)))
		if err != nil {
			return err
		}
		deleted, err = DeleteCascade(r.Context(), tx, h.d, id.OwnerID, slices.Concat(chosen.ids, found.linked(chosen.ids)))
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

// batchUpdate 只改分類、帳戶和日期，連同各自的手續費與另一筆轉帳。和 Node 一樣可以指定父分類。
// 轉帳沒有分類，全選再改分類時略過轉帳，回應的 skippedIds 會列出來。
// Node 只改選取的那一筆：換帳戶之後手續費還留在原本的帳戶，轉帳兩筆的日期會不同，中間幾天的餘額是錯的。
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
	var skipped []string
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
		found, err := chosen.lock(ctx, tx, id.OwnerID)
		if err != nil {
			return err
		}
		if !change.SetCategory && !change.SetAccount && !change.SetDate {
			return httpapi.Reject(http.StatusBadRequest, "無有效更新欄位")
		}
		if len(found.mains(chosen.ids)) > 0 {
			return reject(http.StatusUnprocessableEntity, "FxFeeImmutable", "選取的交易包含國外刷卡手續費，它會跟著原交易一起修改，請改選原交易")
		}
		skipped = nil
		if change.SetCategory && !change.SetAccount && !change.SetDate {
			change.Ids, skipped = found.withoutTransfers(chosen.ids)
			if len(change.Ids) == 0 {
				return httpapi.Reject(http.StatusBadRequest, "轉帳沒有分類，請改選收入或支出")
			}
		}
		if change.SetAccount {
			if err := checkMove(ctx, tx, id.OwnerID, truthy(fields["accountId"]), chosen.ids, found); err != nil {
				return err
			}
		}
		change.LinkedIds, change.NowMs = found.linked(change.Ids), httpapi.NextVersion(h.d.NowMS(), found.newest())
		q := dbq.New(tx)
		if err := q.TransactionsBatchUpdate(ctx, change); err != nil {
			return err
		}
		var peers []string
		if change.SetAccount || change.SetDate {
			peers = found.peers(chosen.ids)
		}
		if len(peers) > 0 {
			if err := q.TransactionsBatchPeers(ctx, dbq.TransactionsBatchPeersParams{
				SetDate: change.SetDate, Date: change.Date, SetAccount: change.SetAccount, AccountID: deText(change.AccountID),
				NowMs: change.NowMs, UserID: id.OwnerID, Ids: peers,
			}); err != nil {
				return err
			}
		}
		rows, err := eventRows(ctx, tx, id.OwnerID, tags.DedupeIDs(slices.Concat(change.Ids, peers)))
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
	affected := chosen.raw
	if len(skipped) > 0 {
		affected = nil
		for i, raw := range chosen.raw {
			if !slices.Contains(skipped, chosen.ids[i]) {
				affected = append(affected, raw)
			}
		}
	}
	return httpapi.JSON(http.StatusOK, struct {
		AffectedIDs   []any    `json:"affectedIds"`
		AffectedCount int      `json:"affectedCount"`
		Updated       int      `json:"updated"`
		UpdatedAt     int64    `json:"updatedAt"`
		SkippedIDs    []string `json:"skippedIds,omitempty"`
	}{affected, len(affected), len(affected), change.NowMs, skipped})
}

// checkMove 檢查選取的交易能不能換到這個帳戶，規則和單筆修改、新增轉帳相同。
func checkMove(ctx context.Context, tx pgx.Tx, ownerID, accountID string, chosen []string, found locked) error {
	if accountID == "" && slices.ContainsFunc(chosen, func(id string) bool { return isTransfer(found[id].Type) && found[id].AccountID != "" }) {
		return invalid("accountId", msgTransferAccount)
	}
	for _, id := range chosen {
		if t := found[id]; t.Type == "expense" && t.AccountID != accountID {
			if disabled, err := DisabledCreditCard(ctx, tx, ownerID, accountID); err != nil {
				return err
			} else if disabled {
				return reject(http.StatusConflict, "CreditCardDisabled", ErrCardDisabled.Error())
			}
			break
		}
	}
	checked := map[string]bool{}
	for _, peer := range found.peers(chosen) {
		other := found[peer].AccountID
		if slices.Contains(chosen, peer) { // 兩筆都選取時會換到同一個帳戶
			other = accountID
		}
		if checked[other] {
			continue
		}
		checked[other] = true
		if err := checkTransferAccounts(ctx, tx, ownerID, accountID, other); err != nil {
			return err
		}
	}
	return nil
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
