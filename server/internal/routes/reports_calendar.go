package routes

import "github.com/es94111/AssetPilot/server/internal/calendar"

func init() { add("reports", calendar.Register) }
