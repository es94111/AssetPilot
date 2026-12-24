package routes

import "github.com/es94111/AssetPilot/server/internal/stockperf"

func init() { add("stocks", stockperf.Register) }
