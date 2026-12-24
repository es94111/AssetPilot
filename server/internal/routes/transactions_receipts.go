package routes

import "github.com/es94111/AssetPilot/server/internal/receipts"

func init() { add("transactions", receipts.Register) }
