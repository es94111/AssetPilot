package backup

import (
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// InputError 對應 BackupInputError，Response 是要送給使用者的回應。
type InputError struct {
	Code string
	// Detail 取代預設的說明，只在每次內容不同時才需要。
	Detail string
}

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
	"unsupported_tables":  {422, "有些資料表用了備份不支援的功能。"},
	"database_read_only":  {503, "資料庫目前是唯讀，無法還原。資料沒有改變。請確認資料庫的空間與 default_transaction_read_only 設定，恢復成可以寫入後再試。"},
	"database_busy":       {503, "資料庫還有其他工作沒有結束，等了 30 秒仍無法開始還原。資料沒有改變，請稍後再試。"},
}

func (e *InputError) Error() string {
	if e.Detail != "" {
		return e.Detail
	}
	return inputErrors[e.Code].message
}

// Response 對應 toResponse，帶有 Cache-Control: no-store。
func (e *InputError) Response() *httpapi.Response {
	return noStore(inputErrors[e.Code].status, map[string]any{"error": e.Error(), "code": e.Code})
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

// RefusedError 表示備份能執行，但結果會讓網站無法使用，或弄丟部署者自己加的東西，所以整個取消。
// Message 說明原因與下一步，可以直接顯示給管理員。
type RefusedError struct {
	Message string
	Err     error
}

func (e *RefusedError) Error() string {
	if e.Err == nil {
		return e.Message
	}
	return e.Message + "（" + e.Err.Error() + "）"
}
func (e *RefusedError) Unwrap() error { return e.Err }
