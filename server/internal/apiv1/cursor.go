package apiv1

import (
	"encoding/base64"
	"encoding/json/v2"
	"math"
	"regexp"

	stdjson "encoding/json"

	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// cursor 對應 V1TransactionCursor，是上一頁最後一筆的排序鍵。
// 外部程式可能存著舊游標，欄位名稱與順序都不能改。
type cursor struct {
	Date      string `json:"date"`
	CreatedAt int64  `json:"createdAt"`
	ID        string `json:"id"`
}

const cursorMaxLength = 512

var cursorPattern = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)

// encode 對應 encodeV1TransactionCursor。
func (c cursor) encode() (string, error) {
	b, err := json.Marshal(c)
	return base64.RawURLEncoding.EncodeToString(b), err
}

// decodeCursor 對應 decodeV1TransactionCursor，格式不符時回傳 false。
func decodeCursor(raw string) (cursor, bool) {
	if len(raw) > cursorMaxLength || !cursorPattern.MatchString(raw) {
		return cursor{}, false
	}
	if len(raw)%4 == 1 { // Node 忽略最後不成組的一個字
		raw = raw[:len(raw)-1]
	}
	b, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil {
		return cursor{}, false
	}
	var fields map[string]any
	// 用第 1 版 encoding/json 的原因見 jsin.Read。
	if stdjson.Unmarshal(b, &fields) != nil || len(fields) != 3 {
		return cursor{}, false
	}
	date, _ := fields["date"].(string)
	createdAt, isNumber := fields["createdAt"].(float64)
	id, _ := fields["id"].(string)
	if !usertime.ValidDate(date) || !isNumber || createdAt != math.Trunc(createdAt) || createdAt < 0 || createdAt > maxSafe ||
		id == "" || textx.Len(id) > maxFilterID {
		return cursor{}, false
	}
	return cursor{date, int64(createdAt), id}, true
}
