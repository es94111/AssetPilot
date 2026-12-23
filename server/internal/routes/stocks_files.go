package routes

import "github.com/es94111/AssetPilot/server/internal/stockfiles"

func init() { add("stocks", stockfiles.Register) }
