package routes

import "github.com/es94111/AssetPilot/server/internal/accounts"

func init() { add("accounts", accounts.Register) }
