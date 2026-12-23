package backup

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// InputError 對應 BackupInputError，Response 是要送給使用者的回應。
type InputError struct{ Code string }

const RestoreInProgress = "restore_in_progress"

var inputErrors = map[string]struct {
	status  int
	message string
}{
	"invalid_request":     {400, "備份請求格式不正確，請確認檔案與密語。"},
	"invalid_passphrase":  {400, "請輸入至少 16 個字元且不超過 1 KiB 的單行備份密語。"},
	"invalid_file":        {400, "請選擇 AssetPilot 的 .apb 或舊版 .sql 備份檔。"},
	"unsupported_version": {400, "這個加密備份版本目前無法還原。"},
	"decryption_failed":   {400, "無法解密備份。請確認密語和檔案是否完整。"},
	"invalid_sql":         {400, "SQL 備份不完整或格式不正確。"},
	RestoreInProgress:     {409, "已有另一個資料庫還原正在執行，請稍後再試。"},
	"incomplete_upload":   {400, "上傳的備份未完整送達。請確認檔案及部署的上傳大小限制。"},
	"too_large":           {413, "備份超過 200 MiB 的 SQL 大小上限。"},
	"database_too_large":  {422, "目前資料庫超過備份的 SQL 大小或陳述式數量上限。"},
	"too_many_statements": {422, "備份超過 50 萬條 SQL 陳述式的上限。"},
}

func (e *InputError) Error() string { return inputErrors[e.Code].message }

// Response 對應 toResponse，帶有 Cache-Control: no-store。
func (e *InputError) Response() *httpapi.Response {
	known := inputErrors[e.Code]
	return noStore(known.status, map[string]any{"error": known.message, "code": e.Code})
}

func noStore(status int, body any) *httpapi.Response {
	resp, err := httpapi.JSON(status, body)
	if err != nil { // 內容都是固定的欄位，不會發生
		resp = httpapi.Empty(http.StatusInternalServerError)
	}
	resp.Header.Set("Cache-Control", "no-store")
	return resp
}

// ValidationError 對應 RestoreValidationError：備份內容不合格，資料庫沒有改變。
type ValidationError struct{ Message string }

func (e *ValidationError) Error() string { return e.Message }

// LimitError 對應 RestoreLimitError。Limit 是 bytes 或 statements。
type LimitError struct{ Limit string }

func (e *LimitError) Error() string {
	if e.Limit == "bytes" {
		return "備份檔過大（上限 200MB）"
	}
	return "備份檔陳述式數量過多（上限 500000）"
}

// TransactionError 對應 RestoreTransactionError。RolledBack 為 true 時，資料庫確定沒有改變。
type TransactionError struct {
	RolledBack bool
	Err        error
}

func (e *TransactionError) Error() string {
	return "PostgreSQL restore transaction failed: " + e.Err.Error()
}
func (e *TransactionError) Unwrap() error { return e.Err }
