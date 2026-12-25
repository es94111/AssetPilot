package attachments

import (
	"context"
	"errors"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"net/url"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const maxUploads = 5

var errNotFound = httpapi.Reject(http.StatusNotFound, "NotFound")

type handlers struct{ d *core.Deps }

// Register 登記交易附件的四個路由，屬於 transactions 群組。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("transactions", "GET /api/transactions/attachments/storage", d.Access.User(h.status))
	rt.API("transactions", "GET /api/transactions/{txId}/attachments", d.Access.User(h.list))
	rt.API("transactions", "POST /api/transactions/{txId}/attachments", d.Access.LedgerWrite(h.upload))
	rt.API("transactions", "DELETE /api/transactions/{txId}/attachments/{attachmentId}", d.Access.LedgerWrite(h.remove))
	rt.API("transactions", "GET /api/transactions/{txId}/attachments/{attachmentId}/file", d.Access.User(h.file))

	apitoken.BindLedger(rt, d, "GET /api/transactions/attachments/storage", h.status, apitoken.FilesRead)
	apitoken.BindLedger(rt, d, "GET /api/transactions/{txId}/attachments", h.list, apitoken.FilesRead)
	apitoken.BindLedger(rt, d, "POST /api/transactions/{txId}/attachments", h.upload, apitoken.FilesWrite)
	apitoken.BindLedger(rt, d, "DELETE /api/transactions/{txId}/attachments/{attachmentId}", h.remove, apitoken.FilesWrite)
	apitoken.BindLedger(rt, d, "GET /api/transactions/{txId}/attachments/{attachmentId}/file", h.file, apitoken.FilesRead)
}

func (h handlers) status(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	status, err := From(h.d).Status(r.Context())
	if err != nil {
		return nil, err
	}
	if !id.IsAdmin { // 伺服器的路徑與儲存桶只給管理員看，一般頁面只用到大小上限。Node 沒有區分
		status.Local.Directory, status.S3 = "", objectstore.Status{Configured: status.S3.Configured, Missing: []string{}}
	}
	return httpapi.JSON(http.StatusOK, status)
}

// owned 對應 ownsTransaction。
func (h handlers) owned(r *http.Request, id auth.Identity) error {
	exists, err := dbq.New(h.d.Store.Pool).AttachmentsTransactionExists(r.Context(),
		dbq.AttachmentsTransactionExistsParams{ID: r.PathValue("txId"), UserID: id.OwnerID})
	if err == nil && !exists {
		err = errNotFound
	}
	return err
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if err := h.owned(r, id); err != nil {
		return nil, err
	}
	rows, err := List(r.Context(), h.d.Store.Pool, id.OwnerID, r.PathValue("txId"))
	if err != nil {
		return nil, err
	}
	ledgerID := ""
	if id.Ledger != nil {
		ledgerID = id.Ledger.ID
	}
	return httpapi.JSON(http.StatusOK, struct {
		Attachments []Item `json:"attachments"`
	}{RequestItems(rows, ledgerID, r.URL.Path)})
}

func (h handlers) audit(r *http.Request, id auth.Identity, action, result string, metadata any) {
	role := "user"
	if id.IsAdmin {
		role = "admin"
	}
	h.d.Audit.WriteOperation(r.Context(), audit.Entry{
		UserID: id.ActorID, LedgerID: id.SharedLedgerID(), Role: role, Action: action, Result: result, Metadata: metadata,
		// 這裡和 Node 一樣存標頭原文，不附上裝置識別碼。
		IPAddress: h.d.ClientIP(r), UserAgent: httpapi.Header(r.Header, "User-Agent"),
	})
}

func (h handlers) upload(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if err := h.owned(r, id); err != nil {
		return nil, err
	}
	files, ok := readPhotos(r)
	if !ok {
		return nil, httpapi.Reject(http.StatusBadRequest, "上傳內容格式無效")
	}
	service := From(h.d)
	storage, maxBytes, err := service.settings(r.Context())
	switch {
	case err != nil:
		return nil, err
	case len(files) == 0:
		return nil, httpapi.Reject(http.StatusBadRequest, "請選擇照片")
	case len(files) > maxUploads:
		return nil, httpapi.Reject(http.StatusBadRequest, "單筆交易最多上傳 5 張照片")
	}
	txID := r.PathValue("txId")
	var body struct {
		Attachments []uploaded `json:"attachments"`
	}
	var total int64
	failed := func(err error) (*httpapi.Response, error) {
		h.audit(r, id, "upload_transaction_photo", "failed", struct {
			TransactionID string `json:"transaction_id"`
			Storage       string `json:"storage"`
			Reason        string `json:"failure_reason"`
		}{txID, storage, textx.Slice(err.Error(), 200)})
		return h.failed(r, err)
	}
	// 全部檢查過才寫入。Node 邊檢查邊寫入，第二張選錯時第一張已經存好，重新上傳就會重複。
	for _, file := range files {
		if _, err := checkUpload(file, maxBytes); err != nil {
			return failed(err)
		}
	}
	for _, file := range files {
		// 儲存中途失敗時，前面成功的照片仍會保留，和 Node 相同。
		saved, err := service.add(r.Context(), id.OwnerID, txID, storage, maxBytes, file)
		if errors.Is(err, errGone) {
			return nil, errNotFound
		}
		if err != nil {
			return failed(err)
		}
		body.Attachments = append(body.Attachments, saved)
		total += saved.ByteSize
	}
	h.audit(r, id, "upload_transaction_photo", "success", struct {
		TransactionID string `json:"transaction_id"`
		Storage       string `json:"storage"`
		Rows          int    `json:"rows"`
		ByteSize      int64  `json:"byteSize"`
	}{txID, storage, len(body.Attachments), total})
	return httpapi.JSON(http.StatusCreated, body)
}

func (h handlers) remove(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if err := h.owned(r, id); err != nil {
		return nil, err
	}
	txID, attachmentID := r.PathValue("txId"), r.PathValue("attachmentId")
	deleted, err := From(h.d).Delete(r.Context(), id.OwnerID, txID, attachmentID)
	if err != nil {
		return nil, err
	}
	if !deleted {
		return nil, errNotFound
	}
	h.audit(r, id, "delete_transaction_photo", "success", struct {
		TransactionID string `json:"transaction_id"`
		AttachmentID  string `json:"attachment_id"`
	}{txID, attachmentID})
	return httpapi.JSON(http.StatusOK, struct {
		OK bool `json:"ok"`
	}{true})
}

// 只有這些點陣圖可以直接在瀏覽器顯示。其他類型（例如早期存的 SVG）一律當成下載檔，
// 避免在本站執行裡面夾帶的程式。
var inlineTypes = map[string]bool{
	"image/jpeg": true, "image/png": true, "image/gif": true, "image/webp": true,
	"image/avif": true, "image/heic": true, "image/tiff": true,
}

func (h handlers) file(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	row, err := dbq.New(h.d.Store.Pool).AttachmentsGet(r.Context(), dbq.AttachmentsGetParams{
		ID: r.PathValue("attachmentId"), TransactionID: r.PathValue("txId"), UserID: id.OwnerID,
	})
	if noRows(err) {
		return nil, errNotFound
	}
	if err != nil {
		return nil, err
	}
	file, err := From(h.d).Read(r.Context(), Row(row))
	if err != nil {
		return h.failed(r, err)
	}
	contentType, disposition := "application/octet-stream", "attachment"
	if inlineTypes[strings.ToLower(file.MimeType)] {
		contentType, disposition = file.MimeType, "inline"
	}
	resp := httpapi.Bytes(http.StatusOK, contentType, file.Body)
	resp.Header.Set("Content-Disposition", disposition+`; filename="`+encodeURIComponent(file.Filename)+`"`)
	resp.Header.Set("X-Content-Type-Options", "nosniff")
	resp.Header.Set("Cache-Control", "private, max-age=300")
	return resp, nil
}

// failed 對應路由最後的 catch：把原因直接回給使用者。選錯檔案是 400，Node 一律回 500。
// 資料庫的錯誤交給外層，才會依情況回 503，也不會帶出 SQL。
func (h handlers) failed(r *http.Request, err error) (*httpapi.Response, error) {
	var pg *pgconn.PgError
	if store.IsUnavailable(err) || errors.Is(err, store.ErrLedgerGone) || errors.As(err, &pg) || errors.Is(err, context.Canceled) {
		return nil, err
	}
	if bad, ok := errors.AsType[badPhoto](err); ok {
		return nil, httpapi.Reject(http.StatusBadRequest, bad.Error())
	}
	h.d.Log.Error("照片處理失敗", "event", "attachment_failed", "method", r.Method, "err", err, "cause", errors.Unwrap(err))
	return httpapi.JSON(http.StatusInternalServerError, struct {
		Error string `json:"error"`
	}{err.Error()})
}

var componentReplacer = strings.NewReplacer("+", "%20", "%21", "!", "%27", "'", "%28", "(", "%29", ")", "%2A", "*")

func encodeURIComponent(v string) string { return componentReplacer.Replace(url.QueryEscape(v)) }

var (
	formField    = regexp.MustCompile(`(?i)^form-data;\s*name="([^"\r\n]*)"(?:;\s*filename="([^"\r\n]*)")?`)
	formReplacer = strings.NewReplacer("%22", `"`, "%0A", "\n", "%0a", "\n", "%0D", "\r", "%0d", "\r")
)

// readPhotos 對應 request.formData() 與 getAll("photos")，略過文字欄位和空檔案。
// 內容不是表單時回傳 false。大小已由 httpapi 限制在 10 MiB。
//
// 檔名自己從標頭讀：標準庫的 FileName 會去掉路徑，也不處理瀏覽器寫成 %22 的引號。
func readPhotos(r *http.Request) ([]upload, bool) {
	kind, params, err := mime.ParseMediaType(httpapi.Header(r.Header, "Content-Type"))
	if err == nil && kind == "application/x-www-form-urlencoded" {
		return nil, true
	}
	if err != nil || kind != "multipart/form-data" || params["boundary"] == "" {
		return nil, false
	}
	var files []upload
	for form := multipart.NewReader(r.Body, params["boundary"]); ; {
		part, err := form.NextRawPart()
		if err == io.EOF { //nolint:errorlint // 包過的 EOF 代表內容被截斷，不是正常結束
			return files, true
		}
		if err != nil {
			return nil, false
		}
		disposition := part.Header.Get("Content-Disposition")
		m := formField.FindStringSubmatchIndex(disposition)
		if m == nil {
			return nil, false
		}
		if strings.HasPrefix(r.URL.Path, "/api/v1/ledger/") && strings.EqualFold(part.FormName(), "ledgerId") {
			return nil, false
		}
		body, err := io.ReadAll(part)
		if err != nil {
			return nil, false
		}
		if m[4] < 0 || len(body) == 0 || formReplacer.Replace(disposition[m[2]:m[3]]) != "photos" {
			continue
		}
		file := upload{filename: string([]rune(formReplacer.Replace(disposition[m[4]:m[5]]))), mimeType: part.Header.Get("Content-Type"), body: body}
		if file.filename == "" {
			file.filename = "photo"
		}
		files = append(files, file)
		if len(files) > maxUploads { // 已確定會拒絕，不再收集其餘照片。
			return files, true
		}
	}
}
