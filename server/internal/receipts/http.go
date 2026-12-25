// Package receipts 辨識收據照片，回傳可以預填到新增交易表單的草稿。
//
// 對應 lib/receiptOcr.ts、receiptOcrCore.ts、receiptOcrRequest.ts 與 receipt-ocr 端點。
// 不寫入交易，也不保存上傳的圖片。沒有設定或辨識失敗時回 200 並說明原因，讓使用者改成手動輸入。
package receipts

import (
	"context"
	"errors"
	"math"
	"net/http"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type handlers struct{ d *core.Deps }

// Register 登記收據辨識。只讀取資料，所以不順便執行自動入帳。
func Register(rt *httpapi.Router, d *core.Deps) {
	rt.API("transactions", "POST /api/transactions/receipt-ocr", d.Access.User(handlers{d}.scan, access.SkipAutomatic()))
	apitoken.BindLedger(rt, d, "POST /api/transactions/receipt-ocr", handlers{d}.scan, apitoken.ReceiptsRecognize, apitoken.FilesRead)
}

var allowedTypes = []string{"image/jpeg", "image/png", "image/gif", "image/webp", "image/avif", "image/heic", "text/plain"}

type outcome struct {
	Status   string   `json:"status"`
	Provider string   `json:"provider"`
	Draft    *Draft   `json:"draft"`
	Warnings []string `json:"warnings"`
	Message  string   `json:"message,omitzero"`
}

func (h handlers) scan(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	p := load(h.d.Env)
	longest := int(math.Ceil(float64(p.maxBytes)*4/3)) + 1024
	parsed, err := jsin.ReadLimited(r, int64(longest)+32<<10)
	if errors.Is(err, jsin.ErrTooLarge) {
		return nil, httpapi.Reject(http.StatusRequestEntityTooLarge, "請求內容超過大小上限")
	}
	body, ok := parsed.(map[string]any)
	if err != nil || !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, "請求內容格式無效")
	}
	txID, fileID := idOf(body["transactionId"]), idOf(body["attachmentId"])
	refused := func(warning, message string) (*httpapi.Response, error) {
		name := p.configured
		if name == "" {
			name = "none"
		}
		return httpapi.JSON(http.StatusOK, outcome{Status: "failed", Provider: name, Warnings: []string{warning}, Message: message})
	}

	var image []byte
	var mimeType string
	source := "upload"
	if txID != "" || fileID != "" {
		if txID == "" || fileID == "" {
			return nil, httpapi.Reject(http.StatusBadRequest, "需同時提供交易與附件識別碼")
		}
		// 別人的附件和不存在的一樣回 404。
		row, err := dbq.New(h.d.Store.Pool).AttachmentsGet(r.Context(), dbq.AttachmentsGetParams{ID: fileID, TransactionID: txID, UserID: id.OwnerID})
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, httpapi.Reject(http.StatusNotFound, "NotFound")
		}
		if err != nil {
			return nil, err
		}
		if image, err = h.stored(r.Context(), attachments.Row(row), p.maxBytes); err != nil {
			if errors.Is(err, errTooBig) {
				return refused("image_unreadable", errTooBig.Error())
			}
			return refused("image_unreadable", "無法讀取收據影像")
		}
		mimeType, source = strings.ToLower(row.MimeType), "attachment"
	} else {
		var bad *uploadError
		if image, mimeType, bad = decodeUpload(body["imageBase64"], body["mimeType"], longest, p.maxBytes); bad != nil {
			return nil, httpapi.Reject(bad.status, bad.message)
		}
	}
	if !slices.Contains(allowedTypes, mimeType) {
		return refused("unsupported_mime_type", "不支援的影像格式")
	}

	out, err := h.run(r.Context(), p, image, mimeType, id.Timezone)
	if err != nil {
		return nil, err
	}
	h.record(r, id, out, source)
	return httpapi.JSON(http.StatusOK, out)
}

func idOf(v any) string {
	if !jsin.Truthy(v) {
		return ""
	}
	return textx.Trim(jsin.Text(v))
}

var errTooBig = errors.New("影像超過 OCR 上限")

// stored 對應 readAttachmentImageForOcr，透過附件套件讀取並解密。
func (h handlers) stored(ctx context.Context, row attachments.Row, most int) ([]byte, error) {
	if row.ByteSize != nil && *row.ByteSize > int64(most) {
		return nil, errTooBig
	}
	file, err := attachments.From(h.d).Read(ctx, row)
	if err == nil && len(file.Body) > most {
		err = errTooBig
	}
	return file.Body, err
}

// run 對應 runReceiptOcr。辨識失敗不算錯誤，回傳的 err 只有伺服器本身的問題。
func (h handlers) run(ctx context.Context, p provider, image []byte, mimeType, timezone string) (outcome, error) {
	out := outcome{Status: "failed", Provider: p.name, Draft: &Draft{}}
	switch {
	case !p.ready():
		out.Status, out.Warnings, out.Message = "unavailable", []string{"provider_not_configured"}, "未設定 OCR 供應商"
		return out, nil
	case len(image) == 0:
		out.Warnings, out.Message = []string{"image_empty"}, "影像內容為空"
		return out, nil
	}
	reply, err := p.recognize(ctx, h.d.HTTP, image, mimeType)
	if err != nil {
		out.Warnings, out.Message = []string{"provider_error"}, "OCR 辨識失敗："+textx.Slice(err.Error(), 120)
		return out, nil
	}
	draft, warnings, err := parse(reply, h.d.Now(), timezone)
	if err != nil {
		return outcome{}, err
	}
	return outcome{Status: "ok", Provider: p.name, Draft: &draft, Warnings: warnings}, nil
}

type scanAudit struct {
	Provider string     `json:"provider"`
	Status   string     `json:"status"`
	Source   string     `json:"source"`
	Fields   scanFields `json:"fields"`
	Warnings []string   `json:"warnings"`
}

// scanFields 只記下哪些欄位辨識得出來，不記內容。
type scanFields struct {
	Amount   bool `json:"amount"`
	Date     bool `json:"date"`
	Merchant bool `json:"merchant"`
}

// record 寫入稽核，不含影像與金額。source 是 attachment 或 upload。
func (h handlers) record(r *http.Request, id auth.Identity, out outcome, source string) {
	e := audit.Entry{UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: "user", Action: "receipt_ocr", Result: "failed", Metadata: scanAudit{
		out.Provider, out.Status, source, scanFields{out.Draft.Amount != nil, out.Draft.Date != nil, out.Draft.Merchant != nil}, out.Warnings,
	}}
	if id.IsAdmin {
		e.Role = "admin"
	}
	if out.Status == "ok" {
		e.Result = "success"
	}
	e.IPAddress, e.UserAgent = h.d.Audit.Client(r)
	h.d.Audit.WriteOperation(r.Context(), e)
}
