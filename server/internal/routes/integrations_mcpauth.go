package routes

import "github.com/es94111/AssetPilot/server/internal/mcpauth"

func init() { add("integrations", mcpauth.RegisterUser) }
