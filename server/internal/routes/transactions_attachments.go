package routes

import "github.com/es94111/AssetPilot/server/internal/attachments"

func init() { add("transactions", attachments.Register) }
