package adminsystem

import (
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/letter/lettertest"
)

func TestLetterSamples(t *testing.T) {
	at := time.Date(2026, 12, 31, 9, 30, 0, 0, time.FixedZone("", 8*3600))
	for name, origin := range map[string]string{"test": "https://asset.example.com", "test-no-url": ""} {
		mail, err := testLetter("admin@example.com", origin, at)
		if err != nil {
			t.Fatal(err)
		}
		lettertest.Check(t, name, mail)
		lettertest.Same(t, name, mail)
		if strings.Contains(mail.HTML, `href="http`) != (origin != "") || strings.Contains(mail.Text, "APP_URL") != (origin == "") {
			t.Errorf("%s 的連結或說明不對：\n%s", name, mail.Text)
		}
	}
}
