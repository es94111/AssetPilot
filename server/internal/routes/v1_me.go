package routes

import "github.com/es94111/AssetPilot/server/internal/apitoken"

func init() { add("v1", apitoken.RegisterV1) }
