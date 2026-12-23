package routes

import (
	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/tags"
)

func init() {
	add("categories", categories.Register)
	add("categories", tags.Register)
}
