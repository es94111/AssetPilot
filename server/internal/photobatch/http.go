// Package photobatch 是後台「壓縮既有照片」與「加密既有照片」的 API。處理本身在 attachments。
//
// 不能放在 attachments：這兩支要拿 backup 的還原鎖，而 backup 屬於更上層。
package photobatch

import (
	"cmp"
	"context"
	"errors"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type handlers struct{ d *core.Deps }

// Register 登記兩支照片批次處理。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("admin", "POST /api/admin/transaction-photos/compress", d.Access.Admin(h.compress))
	rt.API("admin", "POST /api/admin/transaction-photos/encrypt", d.Access.Admin(h.encrypt))
}

// counts 是稽核的內容。加密沒有 byteSize，壓縮就算沒有處理任何照片也要寫 0。
type counts struct {
	Rows     int    `json:"rows"`
	Skipped  int    `json:"skipped"`
	Errors   int    `json:"errors"`
	ByteSize *int64 `json:"byteSize,omitzero"`
}

func (h handlers) compress(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var out attachments.Compressed
	err := h.exclusive(r, func(ctx context.Context) (err error) {
		out, err = attachments.From(h.d).CompressExisting(ctx)
		return err
	})
	const action = "compress_transaction_photos"
	if err != nil {
		return h.failed(r, id, action, "照片壓縮失敗", err)
	}
	h.audit(r, id, action, "success", counts{out.Recompressed, out.Skipped, out.Failed, &out.BytesAfter})
	return httpapi.JSON(http.StatusOK, out)
}

func (h handlers) encrypt(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var out attachments.Encrypted
	err := h.exclusive(r, func(ctx context.Context) (err error) {
		out, err = attachments.From(h.d).EncryptExisting(ctx)
		return err
	})
	const action = "encrypt_transaction_photos"
	if err != nil {
		return h.failed(r, id, action, "照片加密失敗", err)
	}
	if !out.Enabled {
		return httpapi.JSON(http.StatusBadRequest, struct {
			Error string `json:"error"`
			attachments.Encrypted
		}{"尚未設定 PHOTO_MASTER_KEY，無法加密照片", out})
	}
	h.audit(r, id, action, "success", counts{Rows: out.Encrypted, Skipped: out.AlreadyEncrypted + out.Skipped, Errors: out.Failed})
	return httpapi.JSON(http.StatusOK, out)
}

// exclusive 在還原鎖裡執行，備份或還原期間不會改到照片。管理員離開頁面後仍會做完。
func (h handlers) exclusive(r *http.Request, run func(context.Context) error) error {
	return backup.From(h.d).WithRestoreLock(context.WithoutCancel(r.Context()), run)
}

func (h handlers) audit(r *http.Request, id auth.Identity, action, result string, metadata any) {
	ip, agent := h.d.Audit.Client(r)
	h.d.Audit.WriteOperation(r.Context(), audit.Entry{
		UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "admin", Action: action, IPAddress: ip, UserAgent: agent, Result: result, Admin: true, Metadata: metadata,
	})
}

func (h handlers) failed(r *http.Request, id auth.Identity, action, fallback string, err error) (*httpapi.Response, error) {
	var busy *backup.InputError
	if errors.As(err, &busy) && busy.Code == backup.RestoreInProgress {
		// 文字和 InputError.Response() 不同，這兩支 API 在 Node 有自己的說明，也沒有 code。
		return nil, httpapi.Reject(http.StatusConflict, "資料庫備份、還原或照片維護中，請稍後再試。")
	}
	if store.IsUnavailable(err) {
		return nil, err
	}
	h.audit(r, id, action, "failed", struct {
		Reason string `json:"failure_reason"`
	}{textx.Slice(err.Error(), 200)})
	return nil, httpapi.Reject(http.StatusInternalServerError, cmp.Or(err.Error(), fallback))
}
