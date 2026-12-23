package transactions

import (
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/webhooks"
)

// restoreCreated 刪除 AI 建立的交易，效果和手動刪除相同。
func (h handlers) restoreCreated(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, txID := r.Context(), r.PathValue("txId")
	var (
		deleted Deleted
		linked  string
	)
	err := h.inLock(ctx, id.OwnerID, func(tx pgx.Tx) error {
		t, err := lockOne(ctx, tx, id.OwnerID, txID)
		switch {
		case err != nil:
			return err
		case t == nil:
			return httpapi.Reject(http.StatusNotFound, "NotFound")
		case t.AiCreated != 1:
			return reject(http.StatusConflict, "NotRestorable", "此交易並非 AI／MCP 建立，無法以此方式還原")
		}
		linked = deText(t.LinkedID)
		rows, err := eventRows(ctx, tx, id.OwnerID, []string{txID})
		if err != nil {
			return err
		}
		deleted, err = DeleteCascade(ctx, tx, h.d, id.OwnerID, []string{txID, linked})
		if err != nil {
			return err
		}
		notify, err := emitAll(ctx, tx, h.d, id.OwnerID, webhooks.TransactionDeleted, rows)
		deleted.after = append(deleted.after, notify)
		return err
	})
	if err != nil {
		return nil, err
	}
	deleted.AfterCommit()
	h.audit(r, id, "restore_ai_created_transaction", struct {
		ID     string `json:"transaction_id"`
		Linked string `json:"linked_transaction_id"`
	}{txID, linked})
	return httpapi.JSON(http.StatusOK, struct {
		OK         bool     `json:"ok"`
		RemovedIDs []string `json:"removedIds"`
	}{true, deleted.IDs})
}

// audit 記錄還原操作。Node 只傳使用者編號，所以管理員也記成一般使用者。
func (h handlers) audit(r *http.Request, id auth.Identity, action string, metadata any) {
	h.d.Audit.SensitiveAction(r, auth.Identity{ActorID: id.ActorID, Ledger: id.Ledger}, action, "success", metadata)
}

// previewNote 顯示 AI 修改備註之前的內容，讓使用者決定要不要還原。
func (h handlers) previewNote(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	t, err := dbq.New(h.d.Store.Pool).TransactionsGet(r.Context(), dbq.TransactionsGetParams{ID: r.PathValue("txId"), UserID: id.OwnerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, httpapi.Reject(http.StatusNotFound, "NotFound")
	}
	if err != nil {
		return nil, err
	}
	out := struct {
		OK          bool    `json:"ok"`
		Restorable  bool    `json:"restorable"`
		PreAINote   *string `json:"preAiNote"`
		CurrentNote string  `json:"currentNote"`
		UpdatedAt   int64   `json:"updatedAt"`
	}{OK: true, Restorable: t.NoteAiModified == 1, CurrentNote: deText(t.Note), UpdatedAt: deInt(t.UpdatedAt)}
	if out.Restorable {
		out.PreAINote = &t.PreAiNote
	}
	return httpapi.JSON(http.StatusOK, out)
}

func (h handlers) restoreNote(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	ctx, txID := r.Context(), r.PathValue("txId")
	expected := jsin.Read(r.Body, bodyLimit)["expectedUpdatedAt"]
	var (
		note   string
		nowMS  int64
		notify func()
	)
	err := h.inLock(ctx, id.OwnerID, func(tx pgx.Tx) error {
		t, err := lockOne(ctx, tx, id.OwnerID, txID)
		if err != nil {
			return err
		}
		if t == nil {
			return httpapi.Reject(http.StatusNotFound, "NotFound")
		}
		if err := httpapi.CheckVersion(deInt(t.UpdatedAt), expected); err != nil {
			if stale, ok := errors.AsType[*httpapi.RejectError](err); ok && stale.Response.Status == http.StatusConflict {
				return reject(http.StatusConflict, "NoteChanged", "目前備註已是最新狀態，請重新查看該筆交易後再判斷是否還原")
			}
			return err
		}
		if t.NoteAiModified != 1 {
			return reject(http.StatusConflict, "NotRestorable", "此交易目前沒有可還原的備註修改紀錄")
		}
		note, nowMS = t.PreAiNote, httpapi.NextVersion(h.d.NowMS(), deInt(t.UpdatedAt))
		err = dbq.New(tx).TransactionsRestoreNote(ctx, dbq.TransactionsRestoreNoteParams{Note: note, NowMs: nowMS, ID: txID, UserID: id.OwnerID})
		if err != nil {
			return err
		}
		rows, err := eventRows(ctx, tx, id.OwnerID, []string{txID})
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
	h.audit(r, id, "restore_ai_modified_note", struct {
		ID string `json:"transaction_id"`
	}{txID})
	return httpapi.JSON(http.StatusOK, struct {
		OK        bool   `json:"ok"`
		Note      string `json:"note"`
		UpdatedAt int64  `json:"updatedAt"`
	}{true, note, nowMS})
}
