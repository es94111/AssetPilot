package routes

import "github.com/es94111/AssetPilot/server/internal/account"

func init() { add("login", account.RegisterLogin) }
