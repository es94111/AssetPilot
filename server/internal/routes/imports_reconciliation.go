package routes

import "github.com/es94111/AssetPilot/server/internal/reconciliation"

func init() { add("imports", reconciliation.Register) }
