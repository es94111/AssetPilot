package routes

import "github.com/es94111/AssetPilot/server/internal/notices"

func init() {
	add("app", notices.RegisterApp)
	add("admin", notices.RegisterAdmin)
}
