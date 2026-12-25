// Package db 內嵌資料表結構與預設資料。
//
// schema.sql 由 Node 的 initDB() 在空的 PostgreSQL 17 建立後，用同版 pg_dump 匯出。
// v8.1.0 新增的欄位同步記在 grants.sql。
package db

import _ "embed"

//go:embed schema.sql
var Schema string

//go:embed grants.sql
var Grants string

//go:embed seed.sql
var Seed string

// Fingerprint 是 schema.sql 建出的結構摘要，每行是種類、名稱和定義的雜湊。
// 用 go run ./cmd/schema fingerprint 重新產生，不要手改。
//
//go:embed schema.fingerprint
var Fingerprint string

// Upgraded 是舊版升級上來的資料庫已知的結構差異。
//
//go:embed schema.upgraded
var Upgraded string

// Legacy 是由 SQLite 搬來的資料庫已知的結構差異。
//
//go:embed schema.legacy
var Legacy string

// LedgerOwner 和 Invoices 是還原舊備份時補齊結構用的 SQL，可以重複執行。
//
//go:embed ledger_owner.sql
var LedgerOwner string

//go:embed invoices.sql
var Invoices string
