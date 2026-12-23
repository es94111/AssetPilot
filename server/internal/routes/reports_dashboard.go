package routes

import "github.com/es94111/AssetPilot/server/internal/dashboard"

func init() { add("reports", dashboard.Register) }
