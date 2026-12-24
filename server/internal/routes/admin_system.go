package routes

import (
	"github.com/es94111/AssetPilot/server/internal/adminsystem"
	"github.com/es94111/AssetPilot/server/internal/servertime"
	"github.com/es94111/AssetPilot/server/internal/statsreport"
)

func init() {
	add("admin", adminsystem.Register)
	add("admin", servertime.Register)
	add("admin", statsreport.Register)
}
