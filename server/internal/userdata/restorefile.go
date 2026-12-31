package userdata

import (
	"context"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// maxBundle 對應 MAX_BUNDLE_BYTES。
const maxBundle = 200 << 20

type tableSummary struct {
	Inserted int `json:"inserted"`
	Skipped  int `json:"skipped"`
	Kept     int `json:"kept,omitzero"` // 略過的裡面，內容不同但沿用目前設定的，只有預算會有
}

type restoreSummary struct {
	PerTable            map[string]*tableSummary `json:"perTable"`
	AttachmentsRestored int                      `json:"attachmentsRestored"`
	AttachmentsFailed   int                      `json:"attachmentsFailed"`
}

// restoreBundle 對應 POST /api/account/data-bundle：只補回缺少的資料，不刪除也不覆蓋既有的。
func (h handlers) restoreBundle(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	queue := core.Shared(h.d, newTurns)
	done, err := queue.take(r.Context(), id.ActorID) // 先排隊再收檔案，每個人最多一份暫存檔
	if err != nil {
		return nil, err
	}
	defer done()
	limit := queue.uploadTime(r.ContentLength)
	httpapi.AllowSlowUpload(r, queue.uploadIdle, limit) // 已經確認登入，而且每個人只有一份
	file, size, err := upload(r.Body)
	if errors.Is(err, errIncomplete) {
		// 什麼都還沒有做。沒收到回應的 App 靠這筆紀錄知道結果。
		h.writeAudit(r, id, "restore_data_bundle", "failed", map[string]string{"failure_reason": "incomplete_upload"})
	}
	if errors.Is(err, os.ErrDeadlineExceeded) {
		return nil, httpapi.Reject(http.StatusBadRequest, fmt.Sprintf("上傳太慢，所以停止了：超過 %.0f 分鐘沒有收到內容，或總共超過 %.0f 分鐘。沒有補回任何資料，請換較快的網路再試。",
			math.Ceil(queue.uploadIdle.Minutes()), math.Ceil(limit.Minutes())))
	}
	if err != nil {
		return nil, err
	}
	defer func() { _ = file.Close() }()
	switch {
	case size == 0:
		return nil, httpapi.Reject(http.StatusBadRequest, "請選擇要還原的備份檔")
	case size > maxBundle:
		return nil, httpapi.Reject(http.StatusBadRequest, "備份檔過大（上限 200 MB）")
	}
	turn, err := queue.take(r.Context(), everyone)
	if err != nil {
		return nil, err
	}
	defer turn()

	summary, err := h.restore(r.Context(), id, apitoken.RequestedLedgerID(r, nil), file, size)
	if err != nil {
		h.writeAudit(r, id, "restore_data_bundle", "failed", map[string]string{"failure_reason": textx.Slice(err.Error(), 200)})
		var bad bundleError
		if errors.As(err, &bad) {
			return nil, httpapi.Reject(http.StatusBadRequest, bad.Error())
		}
		return nil, err
	}
	inserted, skipped := 0, 0
	for _, t := range summary.PerTable {
		inserted, skipped = inserted+t.Inserted, skipped+t.Skipped
	}
	h.writeAudit(r, id, "restore_data_bundle", "success", struct {
		ByteSize int64 `json:"byteSize"`
		Imported int   `json:"imported"`
		Skipped  int   `json:"skipped"`
	}{size, inserted, skipped})
	message := fmt.Sprintf("還原完成：新增 %d 筆、略過 %d 筆已存在資料、還原圖片 %d 張", inserted, skipped, summary.AttachmentsRestored)
	if kept := summary.PerTable["budgets"].Kept; kept > 0 {
		message += fmt.Sprintf("。有 %d 筆預算沒有加上，因為同一個月份、同一個分類已經設過，沿用目前的金額", kept)
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK      bool   `json:"ok"`
		Message string `json:"message"`
		restoreSummary
	}{true, message, summary})
}

// restore 對應 restoreUserBundle。
//
// Node 先存照片再寫資料列，失敗時回頭刪除照片。這裡先寫資料列，成功後才存照片，
// 資料列失敗時就沒有照片要收拾。單張照片失敗時兩邊相同，只計入 attachmentsFailed。
func (h handlers) restore(ctx context.Context, id auth.Identity, ledgerID string, file io.ReaderAt, size int64) (restoreSummary, error) {
	// 還原一律寫入這個範圍，無法用備份把資料放進別人的帳本。
	scope, err := bundleScope(ctx, h.d, id, ledgerID)
	if err != nil {
		return restoreSummary{}, err
	}
	files, err := openBundle(file, size)
	if err != nil {
		return restoreSummary{}, err
	}
	if err := checkManifest(files); err != nil {
		return restoreSummary{}, err
	}
	var out restoreSummary
	err = h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) { // 重跑時每張表都從頭讀起
		if err := recheckBundleOwner(ctx, tx, id.ActorID, scope, true); err != nil {
			return err
		}
		if out.PerTable, err = restoreRows(ctx, tx, scope, files); err != nil {
			return err
		}
		return store.BeforeBulkCommit(ctx, tx)
	})
	if err != nil {
		return restoreSummary{}, err
	}
	// 資料已經寫入，使用者離開也要把照片存完。
	err = h.restorePhotos(context.WithoutCancel(ctx), scope, files, &out)
	return out, err
}

func checkManifest(files bundleReader) error {
	v, err := files.manifest()
	if err != nil {
		return err
	}
	manifest, ok := v.(map[string]any)
	switch {
	case !ok:
		return bundleError("備份檔缺少 manifest.json，請確認這是 AssetPilot 完整備份")
	case jsin.String(manifest["format"]) != bundleFormat:
		return bundleError("這不是 AssetPilot 完整備份檔")
	case jsin.Number(manifest["version"]) > bundleVersion:
		return bundleError("備份檔版本較新，請先更新 AssetPilot 後再還原")
	}
	return nil
}

// photoColumns 是還原照片會用到的欄位。儲存位置由目前的設定決定，內容類型由照片本身判斷。
var photoColumns = map[string]bool{"id": true, "transaction_id": true, "filename": true, "mime_type": true, "created_at": true}

// photoTime 是還原照片的總期限。S3 很慢或連不上時每張都要等到逾時，全站唯一的還原順位會一直被占住。
// 時間到了剩下的都算失敗，資料已經還原，再還原一次同一份備份就會補上還沒有的照片。
const photoTime = 30 * time.Minute

// restorePhotos 一次處理一張照片，記憶體裡不會同時有兩張。
func (h handlers) restorePhotos(ctx context.Context, scope ledger.Scope, files bundleReader, out *restoreSummary) error {
	summary := &tableSummary{}
	out.PerTable[attachmentsTable] = summary
	q, seen, deadline := dbq.New(h.d.Store.Pool), map[string]bool{}, h.d.Now().Add(photoTime)
	_, err := files.each(attachmentsTable, photoColumns, func(v row) error {
		id, transactionID := jsin.String(v["id"]), jsin.String(v["transaction_id"])
		if id == "" {
			return nil
		}
		// 同一張列很多次時只處理一次，否則幾十 KB 的備份就能讓伺服器重複解壓縮好幾個小時。
		// 只記 ZIP 裡真的有的照片，清單才不會跟著備份檔的內容無限變大。
		if seen[id] {
			summary.Skipped++
			return nil
		}
		if files.hasPhoto(id) {
			seen[id] = true
		}
		if h.d.Now().After(deadline) {
			out.AttachmentsFailed++
			return nil
		}
		exists, err := q.UserDataAttachmentExists(ctx, id)
		if err != nil {
			return err
		}
		if !exists { // 對應 references 的 transaction_id：照片只能附在自己的交易
			var owned bool
			owned, err = q.UserDataTransactionExists(ctx, dbq.UserDataTransactionExistsParams{ID: transactionID, UserID: scope.OwnerID})
			if err != nil {
				return err
			}
			exists = !owned
		}
		if exists {
			summary.Skipped++
			return nil
		}
		body, ok, err := files.photo(id)
		if err == nil && ok {
			err = attachments.From(h.d).RestoreFromBundle(ctx, scope.OwnerID, attachments.Row{
				ID: id, TransactionID: transactionID, Filename: jsin.String(v["filename"]),
				MimeType: jsin.String(v["mime_type"]), CreatedAt: integer(v["created_at"]),
			}, body)
		}
		switch {
		case store.IsUnavailable(err):
			return err
		case store.IsUnique(err): // 另一個程式剛好先還原了同一張
			summary.Skipped++
		case err != nil || !ok:
			out.AttachmentsFailed++
		default:
			summary.Inserted++
			out.AttachmentsRestored++
		}
		return nil
	})
	return err
}

// integer 對應 Number(value) || 0，太大的數字也當成 0。
func integer(v any) int64 {
	if n := jsin.Number(v); n > -1<<53 && n < 1<<53 {
		return int64(n)
	}
	return 0
}
