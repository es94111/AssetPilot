package routes

import "github.com/es94111/AssetPilot/server/internal/publicapi"

func init() { add("retired", publicapi.RegisterRetired) }
