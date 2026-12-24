package backup

import (
	"context"
	"maps"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"
)

// UnsupportedError 列出備份處理不了的資料表。AssetPilot 自己的資料表一定都支援，
// 會出現的是部署者另外加在 public 的資料表。
type UnsupportedError struct{ Tables []string } // 每項是「名稱（原因）」

func (e *UnsupportedError) Error() string {
	return "有些資料表不是 AssetPilot 建立的，而且用了備份不支援的功能：" + strings.Join(e.Tables, "、") +
		"。還原前的副本也用同一種格式，所以目前無法備份，也無法還原。" +
		"請把這些資料表移到其他 schema（例如先執行 CREATE SCHEMA extra，再對每張表執行 ALTER TABLE 名稱 SET SCHEMA extra），再重試一次。"
}

// findUnsupported 找出不能完整匯出的資料表。匯出成功卻還原不回來，或默默少了東西，都比直接失敗更糟。
func findUnsupported(ctx context.Context, tx pgx.Tx) (reasons map[string][]string, err error) {
	rows, err := queryAll[struct{ Table, Reason string }](ctx, tx, `
		WITH t AS (SELECT c.* FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'f')
		  AND NOT starts_with(c.relname, 'assetpilot_migration_')
		  AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid AND d.deptype = 'e'))
		SELECT relname::text, '分割的資料表' FROM t WHERE relkind = 'p' OR relispartition
		UNION SELECT relname::text, '外部資料表' FROM t WHERE relkind = 'f'
		UNION SELECT relname::text, '名稱以 pg_ 開頭' FROM t WHERE starts_with(relname, 'pg_')
		UNION SELECT relname::text, '繼承' FROM t WHERE relkind = 'r' AND NOT relispartition AND EXISTS (SELECT 1 FROM pg_inherits i WHERE t.oid IN (i.inhrelid, i.inhparent))
		UNION SELECT relname::text, '沒有欄位' FROM t WHERE NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped)
		UNION SELECT relname::text, '規則' FROM t WHERE EXISTS (SELECT 1 FROM pg_rewrite r WHERE r.ev_class = t.oid)
		UNION SELECT relname::text, '排除限制' FROM t WHERE EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = t.oid AND k.contype = 'x')
		UNION SELECT t.relname::text, '自動編號的欄位 ' || a.attname FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
		  LEFT JOIN pg_attrdef d ON d.adrelid = t.oid AND d.adnum = a.attnum
		  WHERE a.attidentity <> '' OR a.attgenerated = '' AND pg_get_expr(d.adbin, d.adrelid) LIKE '%nextval(%'
		UNION SELECT t.relname::text, '計算欄位 ' || a.attname FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 WHERE a.attgenerated <> '' AND NOT a.attisdropped
		UNION SELECT t.relname::text, '指定了定序的欄位 ' || a.attname FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
		  JOIN pg_type y ON y.oid = a.atttypid WHERE a.attcollation <> y.typcollation
		UNION SELECT t.relname::text, '自訂型別 ' || format_type(a.atttypid, NULL) FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
		  JOIN pg_type y ON y.oid = a.atttypid WHERE y.typnamespace <> 'pg_catalog'::regnamespace`)
	if err != nil {
		return nil, err
	}
	reasons = map[string][]string{}
	for _, r := range rows {
		reasons[r.Table] = append(reasons[r.Table], r.Reason)
	}
	return reasons, nil
}

func unsupported(reasons map[string][]string) error {
	if len(reasons) == 0 {
		return nil
	}
	e := &UnsupportedError{}
	for _, table := range slices.Sorted(maps.Keys(reasons)) {
		slices.Sort(reasons[table])
		e.Tables = append(e.Tables, table+"（"+strings.Join(reasons[table], "、")+"）")
	}
	return e
}
