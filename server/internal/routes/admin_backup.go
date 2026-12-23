package routes

import "github.com/es94111/AssetPilot/server/internal/backup"

func init() { add("admin", backup.Register) }
