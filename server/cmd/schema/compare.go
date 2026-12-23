package main

import (
	"context"
	"encoding/json/v2"
	"fmt"
	"maps"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// compare 比對兩個資料庫的物件、欄位順序與預設資料，回傳差異和比對的項目數。
func compare(ctx context.Context, node, file *pgx.Conn) (differences []string, count int, err error) {
	want, err := describe(ctx, node)
	if err != nil {
		return nil, 0, err
	}
	got, err := describe(ctx, file)
	if err != nil {
		return nil, 0, err
	}
	all := maps.Clone(want)
	maps.Copy(all, got)
	for _, name := range slices.Sorted(maps.Keys(all)) {
		n, inNode := want[name]
		f, inFile := got[name]
		switch {
		case !inFile:
			differences = append(differences, fmt.Sprintf("只有 Node 有 %s：%s", name, n))
		case !inNode:
			differences = append(differences, fmt.Sprintf("只有結構檔有 %s：%s", name, f))
		case n != f:
			differences = append(differences, fmt.Sprintf("%s\n  Node：  %s\n  結構檔：%s", name, n, f))
		}
	}
	return differences, len(all), nil
}

func describe(ctx context.Context, conn *pgx.Conn) (map[string]string, error) {
	objects, err := store.SchemaObjects(ctx, conn)
	if err != nil {
		return nil, err
	}
	items := map[string]string{}
	for _, o := range objects {
		items[o.Kind+" "+o.Name] = o.Definition
		if o.Kind != "table" {
			continue
		}
		var order string
		if err := conn.QueryRow(ctx, `SELECT coalesce(string_agg(attname, ',' ORDER BY attnum), '') FROM pg_attribute
			WHERE attrelid = to_regclass($1) AND attnum > 0 AND NOT attisdropped`, pgx.Identifier{"public", o.Name}.Sanitize()).Scan(&order); err != nil {
			return nil, err
		}
		items["column order "+o.Name] = order
		if items["rows "+o.Name], err = seedRows(ctx, conn, o.Name); err != nil {
			return nil, err
		}
	}
	return items, nil
}

// seedRows 把執行當下的毫秒時間換成固定文字，其餘的值都要相同。
func seedRows(ctx context.Context, conn *pgx.Conn, table string) (string, error) {
	// nosemgrep: go.lang.security.audit.sqli.pgx-sqli.pgx-sqli -- 資料表名稱經過 Sanitize 加上引號，來源是測試資料庫的系統表
	rows, err := conn.Query(ctx, "SELECT to_jsonb(t)::text FROM "+pgx.Identifier{"public", table}.Sanitize()+" t")
	if err != nil {
		return "", err
	}
	texts, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return "", err
	}
	for i, text := range texts {
		var row map[string]any
		if err := json.Unmarshal([]byte(text), &row); err != nil {
			return "", err
		}
		for column, value := range row {
			if ms, ok := value.(float64); ok && ms > 1_700_000_000_000 {
				row[column] = "<現在>"
			}
		}
		b, err := json.Marshal(row, json.Deterministic(true))
		if err != nil {
			return "", err
		}
		texts[i] = string(b)
	}
	slices.Sort(texts)
	return fmt.Sprint(texts), nil
}
