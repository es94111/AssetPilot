package routes

import "github.com/es94111/AssetPilot/server/internal/budgets"

func init() { add("budgets", budgets.Register) }
