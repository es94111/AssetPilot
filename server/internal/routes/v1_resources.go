package routes

import "github.com/es94111/AssetPilot/server/internal/apiv1"

func init() { add("v1", apiv1.Register) }
