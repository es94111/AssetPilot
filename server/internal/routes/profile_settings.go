package routes

import "github.com/es94111/AssetPilot/server/internal/usersettings"

func init() { add("profile", usersettings.Register) }
