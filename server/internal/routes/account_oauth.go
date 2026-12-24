package routes

import "github.com/es94111/AssetPilot/server/internal/oauthlogin"

func init() { add("account", oauthlogin.RegisterAccount) }
