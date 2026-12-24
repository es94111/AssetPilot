package routes

import "github.com/es94111/AssetPilot/server/internal/transactions"

func init() { add("transactions", transactions.RegisterBatch) }
