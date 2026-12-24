//go:build !parity

package main

import "github.com/es94111/AssetPilot/server/internal/app"

// instrument 只有雙站比對的測試版才有內容，見 station_parity.go。
func instrument(*app.Options) error { return nil }
