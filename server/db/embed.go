// Package db 內嵌資料表結構與預設資料。
//
// schema.sql 由 Node 的 initDB() 在空的 PostgreSQL 17 建立後，用同版 pg_dump 匯出。
// 改寫期間不改資料表，兩個檔案都不要手改。
package db

import _ "embed"

//go:embed schema.sql
var Schema string

//go:embed seed.sql
var Seed string
