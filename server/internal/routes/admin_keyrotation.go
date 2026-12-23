package routes

import (
	"github.com/es94111/AssetPilot/server/internal/keyrotation"
	"github.com/es94111/AssetPilot/server/internal/photobatch"
)

func init() {
	add("admin", keyrotation.Register)
	add("admin", photobatch.Register)
}
