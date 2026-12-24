package routes

import "github.com/es94111/AssetPilot/server/internal/stocks/stockapi"

func init() { add("stocks", stockapi.Register) }
