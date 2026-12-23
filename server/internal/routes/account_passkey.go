package routes

import "github.com/es94111/AssetPilot/server/internal/login"

func init() { add("account", login.RegisterAccount) }
