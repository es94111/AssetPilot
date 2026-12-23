// Package tags 管理交易標籤，對應 lib/transactionTags.ts、lib/transactionTagRules.ts 與 lib/tagApiError.ts。
//
// 會寫入的函式都接受呼叫端的交易，並且自己鎖住要用的資料列：先依 id 鎖交易，再依 id 鎖標籤。
// 呼叫端需要 store.LockOwner 時，請在呼叫這裡之前取得。
package tags

import (
	"encoding/json"
	"fmt"
	"net/http"
	"regexp"
	"strings"

	"golang.org/x/text/cases"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	NameMaxLength     = 30        // TAG_NAME_MAX_LENGTH，以 JavaScript 的字串長度計算
	MaxPerTransaction = 20        // TAG_MAX_PER_TRANSACTION
	DefaultColor      = "#94a3b8" // TAG_DEFAULT_COLOR
)

// Taggable 對應 TAGGABLE_TYPES：只有收入與支出可以加標籤。
func Taggable(kind string) bool { return kind == "income" || kind == "expense" }

// Error 對應 TagError。Field 只有輸入檢查才有值。
//
// 處理函式直接回傳即可，外層會照 tagErrorResponse 送出 { error, code } 與狀態碼。
// 要自己組回應時（例如公開 API）用 errors.As 取出，或取出其中的 *httpapi.RejectError。
type Error struct {
	Status  int    `json:"-"`
	Message string `json:"error"`
	Code    string `json:"code"`
	Field   string `json:"field,omitzero"`
}

func (e *Error) Error() string { return e.Message }

// Unwrap 讓 httpapi 找到要送出的回應。
func (e *Error) Unwrap() error { return httpapi.RejectBody(e.Status, e) }

func invalid(field, message string) *Error {
	return &Error{Status: http.StatusBadRequest, Message: message, Code: "ValidationError", Field: field}
}

func limitExceeded() *Error {
	return &Error{Status: http.StatusBadRequest, Message: fmt.Sprintf("每筆交易最多 %d 個標籤", MaxPerTransaction), Code: "TagLimitExceeded"}
}

func notFound(message string) *Error {
	return &Error{Status: http.StatusNotFound, Message: message, Code: "NotFound"}
}

func duplicate() *Error {
	return &Error{Status: http.StatusConflict, Message: "標籤名稱已存在", Code: "TagNameDuplicate"}
}

// NormalizeName 對應 normalizeTagName：NFKC、連續空白併成一個、去除前後空白。
func NormalizeName(name string) string {
	return strings.Join(strings.FieldsFunc(textx.NFKC(name), textx.IsSpace), " ")
}

// NameKey 對應 tagNameKey，是判斷名稱重複用的鍵，不分大小寫與全半形。
func NameKey(name string) string { return lower(NormalizeName(name)) }

func lower(s string) string { return cases.Lower(language.Und).String(s) }

// ValidateName 對應 validateTagName，回傳正規化後的名稱。raw 可以直接傳請求欄位，不是字串視為空白。
func ValidateName(raw any) (string, error) {
	text, _ := raw.(string)
	name := NormalizeName(text)
	if name == "" {
		return "", invalid("name", "標籤名稱不可為空")
	}
	if textx.Len(name) > NameMaxLength {
		return "", invalid("name", fmt.Sprintf("標籤名稱最多 %d 字", NameMaxLength))
	}
	return name, nil
}

var colorPattern = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)

// ValidColor 對應 isValidTagColor。
func ValidColor(raw any) bool {
	color, ok := raw.(string)
	return ok && colorPattern.MatchString(color)
}

// ValidateColor 檢查請求的顏色欄位，回傳可以存檔的顏色。
func ValidateColor(raw any) (string, error) {
	if !ValidColor(raw) {
		return "", invalid("color", "顏色格式不正確")
	}
	return raw.(string), nil
}

// NewColor 是新增標籤時的顏色：沒有提供、null 或空字串時用 DefaultColor。
func NewColor(raw any) (string, error) {
	if raw == nil || raw == "" {
		return DefaultColor, nil
	}
	return ValidateColor(raw)
}

// Mode 是多個標籤的篩選方式。
type Mode string

const (
	ModeAny Mode = "any" // 有其中一個就符合
	ModeAll Mode = "all" // 全部都有才符合
)

// ParseMode 對應 parseTagMode，看不懂的值當成 ModeAny。
func ParseMode(raw string) Mode {
	if lower(raw) == string(ModeAll) {
		return ModeAll
	}
	return ModeAny
}

// DedupeIDs 對應 dedupeIds：去除前後空白、空值與重複，保留原順序。
// 接受 []string 或請求裡的陣列，不是陣列時回傳空清單。
func DedupeIDs(raw any) []string {
	list, _ := raw.([]string)
	if items, ok := raw.([]any); ok {
		for _, item := range items {
			if s, ok := item.(string); ok {
				list = append(list, s)
			}
		}
	}
	out, seen := []string{}, map[string]bool{}
	for _, id := range list {
		if id = textx.Trim(id); id != "" && !seen[id] {
			seen[id] = true
			out = append(out, id)
		}
	}
	return out
}

var cellSeparators = regexp.MustCompile(`[|,、;；]`)

// ParseCell 對應 parseTagCell：解析匯入檔的標籤儲存格，也接受舊版的 JSON 陣列文字。
// 太長的名稱會略過，最多回傳 MaxPerTransaction 個。
func ParseCell(cell string) []string {
	text := textx.Trim(cell)
	var parts []string
	var list any
	switch {
	case text == "" || text == "[]":
	case text[0] == '[' && json.Unmarshal([]byte(text), &list) == nil:
		for _, item := range list.([]any) { // 開頭是 [ 的合法 JSON 一定是陣列
			parts = append(parts, jsin.Text(item))
		}
	default:
		parts = cellSeparators.Split(text, -1)
	}
	names, seen := []string{}, map[string]bool{}
	for _, part := range parts {
		name := NormalizeName(part)
		if name == "" || textx.Len(name) > NameMaxLength || seen[lower(name)] {
			continue
		}
		seen[lower(name)] = true
		if names = append(names, name); len(names) == MaxPerTransaction {
			break
		}
	}
	return names
}

// FormatCell 對應 formatTagCell，名稱裡的「|」換成全形，匯出後才能讀回來。
func FormatCell(names []string) string {
	out := make([]string, len(names))
	for i, name := range names {
		out[i] = strings.ReplaceAll(name, "|", "｜")
	}
	return strings.Join(out, "|")
}
