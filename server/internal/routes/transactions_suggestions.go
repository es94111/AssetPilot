package routes

import "github.com/es94111/AssetPilot/server/internal/smartassist"

func init() { add("transactions", smartassist.RegisterTransactions) }
