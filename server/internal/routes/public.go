package routes

import "github.com/es94111/AssetPilot/server/internal/publicapi"

func init() { add("public", publicapi.RegisterPublic) }
