package routes

import (
	"context"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/letter"
	"github.com/es94111/AssetPilot/server/internal/mailer"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

func init() {
	add("ledgers", func(rt *httpapi.Router, d *core.Deps) {
		mail := mailer.From(d)
		d.Ledger.Register(rt, d.Access, func(ctx context.Context, to string, m letter.Letter) error {
			_, err := mail.SendStatsEmail(ctx, mailer.For(to, m))
			return err
		})
	})
	add("ledgers", userdata.RegisterLedgers)
}
