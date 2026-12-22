package store

import (
	"encoding/json/jsontext"
	"math"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

// RowMap 給「把整列資料庫欄位直接攤進回應」的 API 使用。
// 欄位名稱維持 snake_case；BIGINT 與 NUMERIC 都輸出成 JSON 數字。
func RowMap(row pgx.CollectableRow) (map[string]any, error) {
	m, err := pgx.RowToMap(row)
	if err != nil {
		return nil, err
	}
	for k, v := range m {
		if n, ok := v.(pgtype.Numeric); ok {
			if m[k], err = numericJSON(n); err != nil {
				return nil, err
			}
		}
	}
	return m, nil
}

// numericJSON 對應 Node 的 Number(value)：先轉 float64，再用最短寫法輸出。
func numericJSON(n pgtype.Numeric) (any, error) {
	if !n.Valid {
		return nil, nil
	}
	f, err := n.Float64Value()
	if err != nil {
		return nil, err
	}
	return JSNumber(f.Float64), nil
}

// JSNumber 產生與 JSON.stringify 相同的數字文字；NaN 與無限大輸出 null，-0 輸出 0。
func JSNumber(f float64) jsontext.Value {
	if math.IsNaN(f) || math.IsInf(f, 0) {
		return jsontext.Value("null")
	}
	if f == 0 {
		return jsontext.Value("0")
	}
	if a := math.Abs(f); a >= 1e-6 && a < 1e21 {
		return strconv.AppendFloat(nil, f, 'f', -1, 64)
	}
	b := strconv.AppendFloat(nil, f, 'e', -1, 64)
	// Go 寫 1e-07，JavaScript 寫 1e-7。
	if n := len(b); n >= 4 && b[n-2] == '0' && (b[n-3] == '-' || b[n-3] == '+') {
		b = append(b[:n-2], b[n-1])
	}
	return b
}
