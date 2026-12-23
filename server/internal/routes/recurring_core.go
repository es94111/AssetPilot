package routes

import (
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/smartassist"
)

func init() {
	add("recurring", func(rt *httpapi.Router, d *core.Deps) { recurring.Register(rt, d, smartassist.SuggestionActive) })
}
