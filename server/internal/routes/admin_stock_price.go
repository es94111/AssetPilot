package routes

import "github.com/es94111/AssetPilot/server/internal/quotes/quoteapi"

func init() { add("admin", quoteapi.RegisterAdmin) }
