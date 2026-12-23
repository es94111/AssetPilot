package routes

import "github.com/es94111/AssetPilot/server/internal/invoices"

func init() { add("invoices", invoices.Register) }
