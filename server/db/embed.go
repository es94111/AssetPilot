// Package db 內嵌資料表結構與預設資料。
//
// schema.sql 由 Node 的 initDB() 在空的 PostgreSQL 17 建立後，用同版 pg_dump 匯出。
// 之後新增的欄位與資料表，同步記在 Upgrades 列出的檔案。
package db

import _ "embed"

//go:embed schema.sql
var Schema string

//go:embed grants.sql
var grants string

//go:embed push_devices.sql
var pushDevices string

//go:embed apple_grants.sql
var appleGrants string

//go:embed ledger_invites.sql
var ledgerInvites string

// Upgrades 是第 2 版起每一版的升級，照順序執行。內容都已經包含在 schema.sql，可以重複執行。
//
// 發布過的不能再改，要改結構就往後加一版。
var Upgrades = []string{
	grants,        // v8.1.0：AI 工具可以逐項選擇查詢權限與期限
	pushDevices,   // v8.2.0：手機 App 的通知
	appleGrants,   // 支援 Apple 登入授權撤銷
	ledgerInvites, // v8.6.0：在 App 裡看到、接受與婉拒帳本邀請
}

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
