package routes

import "github.com/es94111/AssetPilot/server/internal/export"

func init() {
	add("accounts", export.RegisterAccounts)
	add("categories", export.RegisterCategories)
	add("transactions", export.RegisterTransactions)
	add("reports", export.RegisterReports)
}
