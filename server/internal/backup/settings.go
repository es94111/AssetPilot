package backup

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// pinned 是備份與還原的交易固定使用的設定。部署者可以替資料庫、角色或連線字串設定不同的值，
// 不固定的話，匯出的內容會跟著改變，或根本不能匯出。
var pinned = [][2]string{
	// 結構定義印出來的樣子，要和 sqlschema.go 的規則一致。
	{"quote_all_identifiers", "off"},
	// off 時字串裡的反斜線有特殊意義，檢查時看到的和實際執行的就不一樣。
	{"standard_conforming_strings", "on"},
	// 資料印出來的樣子。小數位數不足時會默默失真，金額與日期的寫法換一台資料庫就可能讀成別的值。
	{"extra_float_digits", "3"},
	{"DateStyle", "ISO, MDY"},
	{"IntervalStyle", "postgres"},
	{"TimeZone", "UTC"},
	{"bytea_output", "hex"},
	{"lc_monetary", "C"},
	{"client_encoding", "UTF8"},
	// off 時陣列裡的 NULL 會讀成文字。
	{"array_nulls", "on"},
	// 整個資料庫要一次讀完或寫完，比平常的查詢久得多。還原另外有自己的期限。
	{"statement_timeout", "0"},
	{"lock_timeout", "0"},
	{"idle_in_transaction_session_timeout", "0"},
	{"transaction_timeout", "0"}, // PostgreSQL 17 起才有
}

// pin 固定 pinned 的設定，直到 tx 結束。
//
// 不寫在連線的啟動參數：連線池代理會拒絕不認得的參數，或把設定留給下一個使用同一條連線的人。
// 這個版本沒有的設定會略過，不會讓交易失敗。
func pin(ctx context.Context, tx pgx.Tx) error {
	names, values := make([]string, len(pinned)), make([]string, len(pinned))
	for i, setting := range pinned {
		names[i], values[i] = setting[0], setting[1]
	}
	_, err := tx.Exec(ctx, `SELECT pg_catalog.set_config(s.name, v.value, true)
		FROM unnest($1::text[], $2::text[]) AS v (name, value) JOIN pg_catalog.pg_settings s ON s.name = v.name`, names, values)
	return err
}
