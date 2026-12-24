package routes

import "github.com/es94111/AssetPilot/server/internal/userdata"

func init() {
	add("account", userdata.RegisterAccount)
	add("admin", userdata.RegisterAdmin)
}
