package obs

import (
	"testing"

	"github.com/getsentry/sentry-go"

	"github.com/es94111/AssetPilot/server/internal/config"
)

func TestReviewValidDSNsStillWork(t *testing.T) {
	const key = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" // 僅驗證格式，不使用實際專案的 DSN。
	for dsn, want := range map[string]string{
		"https://" + key + "@o45.ingest.de.sentry.io/4511":       "https://" + key + "@o45.ingest.de.sentry.io/4511",
		"  https://" + key + "@o45.ingest.us.sentry.io/4511\n":   "https://" + key + "@o45.ingest.us.sentry.io/4511",
		"https://" + key + ":oldsecret@sentry.io/1":              "https://" + key + "@sentry.io/1",
		"http://" + key + "@sentry.internal:9000/2":              "http://" + key + "@sentry.internal:9000/2",
		"https://" + key + "@errors.example.com/sentry/path/7":   "https://" + key + "@errors.example.com/sentry/path/7",
		"https://" + key + "@10.0.0.5:8443/3":                    "https://" + key + "@10.0.0.5:8443/3",
		"https://" + key + "@[2001:4860::1]:9000/3":              "https://" + key + "@[2001:4860::1]:9000/3",
		"https://" + key + "@Sentry.Example.com:443/3":           "https://" + key + "@sentry.example.com/3",
		"https://" + key + "@glitchtip.example.com/1?verify=0#x": "https://" + key + "@glitchtip.example.com/1",
	} {
		env := config.FromMap(map[string]string{"SENTRY_DSN": dsn})
		if got := SentryDSN(env); got != want {
			t.Errorf("%q 得到 %q，預期 %q", dsn, got, want)
		}
		options, ok := sentryOptions(env)
		if !ok {
			t.Errorf("%q 應啟用", dsn)
			continue
		}
		options.Transport = &sentry.MockTransport{}
		client, err := sentry.NewClient(options)
		if err != nil {
			t.Errorf("SDK 不接受 %q：%v", dsn, err)
			continue
		}
		client.Close()
	}
}
