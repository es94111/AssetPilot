package routes

import "github.com/es94111/AssetPilot/server/internal/dividends"

func init() { add("stocks", dividends.Register) }
