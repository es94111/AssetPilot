package routes

import "github.com/es94111/AssetPilot/server/internal/appauth"

func init() { add("login", appauth.Register) }
