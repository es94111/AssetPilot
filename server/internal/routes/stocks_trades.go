package routes

import "github.com/es94111/AssetPilot/server/internal/stocks"

func init() { add("stocks", stocks.RegisterTrades) }
