package mailer

import (
	"slices"
	"strings"
	"testing"
)

func TestProductionSMTPRequiresSTARTTLS(t *testing.T) {
	for _, mode := range []string{"production", ""} {
		t.Run("NODE_ENV="+mode, func(t *testing.T) {
			// An endpoint that omits STARTTLS models a stripped EHLO response.
			f := (&fakeSMTP{extensions: []string{"AUTH PLAIN LOGIN"}}).start(t)
			_, err := service(f.env("NODE_ENV", mode, "SMTP_SECURE", "false", "SMTP_USER", "user", "SMTP_PASSWORD", "dummy-password")).SendStatsEmail(t.Context(), hello)
			if err == nil {
				t.Fatal("production accepted an SMTP endpoint without STARTTLS")
			}
			commands, mails := f.sent()
			if len(mails) != 0 || slices.ContainsFunc(commands, func(command string) bool {
				return strings.HasPrefix(command, "AUTH") || strings.HasPrefix(command, "MAIL FROM:") || command == "DATA"
			}) {
				t.Fatalf("sent credentials or private mail before TLS: %q", commands)
			}
		})
	}
}

func TestProductionSMTPAllowsVerifiedTLS(t *testing.T) {
	config, ca := certificate(t)
	for _, implicit := range []bool{false, true} {
		secure := map[bool]string{true: "true", false: "false"}[implicit]
		f := (&fakeSMTP{tls: config, implicit: implicit, extensions: []string{"AUTH PLAIN"}}).start(t)
		_, err := service(f.env("NODE_ENV", "production", "SMTP_SECURE", secure, "NODE_EXTRA_CA_CERTS", ca, "SMTP_USER", "user", "SMTP_PASSWORD", "dummy-password")).SendStatsEmail(t.Context(), hello)
		if err != nil {
			t.Fatalf("implicit=%v: %v", implicit, err)
		}
		commands, mails := f.sent()
		if len(mails) != 1 || slices.Contains(commands, "STARTTLS") == implicit {
			t.Fatalf("implicit=%v: mail or TLS exchange missing: %q", implicit, commands)
		}
	}
}
